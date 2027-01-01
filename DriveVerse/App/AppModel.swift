import Foundation
import Combine
import os
#if canImport(ActivityKit)
import ActivityKit
#endif

enum LyricsDisplayState: Equatable {
    case idle       // nothing playing yet
    case loading
    case synced([LRCLine])
    case plain(String)
    case instrumental
    case notFound
    case failed
}

/// Central wiring: sources → coordinator → sync engine → lyrics → UI
/// and Live Activity. (Drive Mode keep-alive is added in Phase 7.)
@MainActor
final class AppModel: ObservableObject {
    /// Single shared instance: the SwiftUI scene and the Drive Mode App
    /// Intents (which can launch the process in the background) must drive
    /// the same pipeline.
    static let shared = AppModel()

    static let pollIntervalKey = "spotifyPollInterval"
    static let sourcePinKey = "sourcePin"
    /// UserDefaults key for the "show lyric translation" toggle.
    static let showTranslationKey = "showTranslation"
    /// UserDefaults key for the "show lyric romanization" toggle.
    static let showRomanizationKey = "showRomanization"
    /// UserDefaults key for the Picture-in-Picture floating lyrics toggle.
    static let pipLyricsEnabledKey = "pipLyricsEnabled"
    /// UserDefaults key for single-line Picture-in-Picture lyrics mode.
    static let pipSingleLineKey = "pipSingleLine"

    private static let log = Logger(subsystem: "com.praveetgupta.driveverse", category: "pipeline")

    // MARK: UI state

    @Published private(set) var nowPlaying: NowPlayingState?
    @Published private(set) var lyricsState: LyricsDisplayState = .idle
    /// Which provider served the lyrics currently on screen (nil when from
    /// cache or when nothing was found) — shown in the lyrics screen toolbar.
    @Published private(set) var activeLyricsSourceDescription: String?
    /// Providers that were queried for the current track, in attempt order.
    @Published private(set) var attemptedLyricsProviders: [LyricsProvider] = []
    /// True when the current track's lyrics come from a manual override.
    @Published private(set) var hasLyricsOverride = false
    /// Recent per-provider lookup attempts, for the diagnostics page.
    @Published private(set) var lyricsDiagnostics: [LyricsProviderAttempt] = []
    /// True while the Picture-in-Picture floating lyrics window is showing.
    @Published private(set) var isPiPActive = false
    @Published private(set) var position: LyricsPosition?
    @Published private(set) var appleMusicAuth: MediaAuthStatus = .unknown
    @Published private(set) var spotifyConnected = false
    @Published private(set) var spotifyNeedsReconnect = false
    /// Mirrors `SpotifyAuth.clientID` and `hasSavedClientID` so views that only
    /// observe AppModel (Home, Settings) refresh immediately when the ID changes.
    @Published private(set) var spotifyClientID: String? = nil
    @Published private(set) var spotifyHasClientID = false
    @Published private(set) var spotifyHasSavedClientID = false
    @Published var errorMessage: String?
    /// ActivityKit toggles in Settings, mirrored so the Home setup card can
    /// point at anything that would freeze the lyric tile in the background.
    @Published private(set) var liveActivitiesEnabled = true
    @Published private(set) var frequentUpdatesEnabled = true
    @Published var driveMode = false {
        didSet {
#if os(iOS)
            liveActivity.holdWhilePaused = driveMode
#endif
            syncLiveActivity()
        }
    }

    var sourcePin: SourcePin {
        get { coordinator.pin }
        set {
            objectWillChange.send()
            coordinator.pin = newValue
            UserDefaults.standard.set(newValue.rawValue, forKey: Self.sourcePinKey)
        }
    }

    // MARK: Pipeline

    let spotifyAuth: SpotifyAuth
    private let spotifySource: SpotifySource
#if os(iOS)
    private let appleSource: AppleMusicSource
    private let liveActivity = LiveActivityController()
    private let backgroundKeeper = BackgroundKeeper()
    private let pipLyrics = PiPLyricsController()
#endif
    private let coordinator: NowPlayingCoordinator
    private let syncEngine = SyncEngine()
    private let lyricsService = LyricsService()

    private var cancellables: Set<AnyCancellable> = []
    private var lyricsTask: Task<Void, Never>?
    private var currentSignature: String?
    private var started = false

    init() {
        let auth = SpotifyAuth()
        spotifyAuth = auth
        let spotify = SpotifySource(tokenProvider: auth)
        spotify.activeInterval = {
            let value = UserDefaults.standard.double(forKey: Self.pollIntervalKey)
            return (3...10).contains(value) ? value : SpotifySource.defaultActiveInterval
        }
        spotifySource = spotify

        let applePublisher: AnyPublisher<NowPlayingState?, Never>
#if os(iOS)
        let apple = AppleMusicSource()
        appleSource = apple
#if DEBUG
        if DemoMode.isEnabled {
            applePublisher = Just(DemoMode.state(now: Date())).eraseToAnyPublisher()
            appleMusicAuth = .authorized
        } else {
            applePublisher = apple.statePublisher
        }
#else
        applePublisher = apple.statePublisher
#endif
#else
        applePublisher = Just<NowPlayingState?>(nil).eraseToAnyPublisher()
#endif

        let savedPin = UserDefaults.standard.string(forKey: Self.sourcePinKey)
        coordinator = NowPlayingCoordinator(
            applePublisher: applePublisher,
            spotifyPublisher: spotify.statePublisher,
            pin: savedPin.flatMap(SourcePin.init(rawValue:)) ?? .auto
        )

        syncEngine.offsetMs = LyricOffset.stored
        wire()

#if os(iOS)
        backgroundKeeper.onIssue = { [weak self] message in
            Task { @MainActor in
                self?.errorMessage = message
                self?.driveMode = false
            }
        }
        pipLyrics.onActiveChanged = { [weak self] active in
            Task { @MainActor in
                guard let self else { return }
                self.isPiPActive = active
                // Closing the PiP window by its X button also turns the
                // Settings toggle off, so state never drifts.
                UserDefaults.standard.set(active, forKey: Self.pipLyricsEnabledKey)
            }
        }
        pipLyrics.onError = { [weak self] message in
            Task { @MainActor in
                guard let self else { return }
                self.errorMessage = message
                UserDefaults.standard.set(false, forKey: Self.pipLyricsEnabledKey)
            }
        }
#endif
    }

    func start() {
        guard !started else { return }
        started = true
        refreshLiveActivityFlags()
#if os(iOS)
        if pipLyricsEnabled && !isPiPActive {
            startPiP()
        }
#endif
#if DEBUG
        guard !DemoMode.isEnabled else {
            // Demo mode never touches the real sources — no media prompt, no
            // Spotify polling — but the sync engine still runs on the fixed track.
            syncEngine.startTicking()
            return
        }
#endif
#if os(iOS)
        appleSource.start()
#endif
        spotifySource.start()
        syncEngine.startTicking()
    }

    /// Called when the scene returns to .active: any background stretch may
    /// have left the lyric index stale (missed notifications, old anchors),
    /// so force-fresh reads from both sources; the sync engine's seek
    /// detection snaps the line immediately.
    func foregroundResync() {
        guard started else { return }
        refreshLiveActivityFlags()
#if os(iOS)
        if pipLyricsEnabled && !isPiPActive {
            startPiP()
        }
#endif
#if DEBUG
        guard !DemoMode.isEnabled else { return }
#endif
#if os(iOS)
        appleSource.refresh()
#endif
        spotifySource.pollNow()
    }

    /// Settings → DriveVerse → Live Activities gates updates outside the app;
    /// read it on every foreground return so the setup card stays truthful.
    private func refreshLiveActivityFlags() {
#if os(iOS) && canImport(ActivityKit)
        let info = ActivityAuthorizationInfo()
        liveActivitiesEnabled = info.areActivitiesEnabled
        frequentUpdatesEnabled = info.frequentPushesEnabled
#endif
    }

    /// Entry point for the Start Drive Mode intent. May run with the app
    /// launched straight into the background, where the LiveActivityIntent
    /// grant is the only legal way to request an activity — so one is started
    /// immediately (a placeholder until music plays); everything after that
    /// is a plain background update.
    func startDriveSession() {
#if os(iOS)
        start()
        liveActivity.beginSession(state: nowPlaying, position: position)
        driveMode = true
        foregroundResync()
#endif
    }

    /// Entry point for the Stop Drive Mode intent (leaving the car): stop
    /// holding the session and take the tile down right away.
    func stopDriveSession() {
        driveMode = false
#if os(iOS)
        Task { await liveActivity.endNow() }
#endif
    }

    // MARK: Actions

#if os(iOS)
    @discardableResult
    func connectSpotify() async -> Bool {
        do {
            try await spotifyAuth.connect()
            errorMessage = nil
            return true
        } catch SpotifyAuthError.missingClientID {
            errorMessage = String(localized: "No Spotify Client ID. Enter one in Settings → Spotify.", locale: AppLanguage.currentLocale)
            return false
        } catch {
            errorMessage = String(localized: "Spotify connection failed. Try again.", locale: AppLanguage.currentLocale)
            return false
        }
    }
#endif

    func disconnectSpotify() {
        spotifyAuth.disconnect()
    }

    /// Updates the Spotify Client ID at runtime from Settings, so a
    /// pre-built IPA can connect Spotify without rebuilding.
    @discardableResult
    func updateSpotifyClientID(_ id: String) -> Bool {
        spotifyAuth.updateClientID(id)
    }

    func retryLyrics() {
        guard let state = nowPlaying else { return }
        currentSignature = LyricsMatcher.signature(
            title: state.title, artist: state.artist, durationMs: state.durationMs
        )
        fetchLyrics(for: state)
    }

    // MARK: Manual lyrics / timing settings

    /// Queries every enabled provider for a manual lyrics correction.
    func searchLyricsCandidates(title: String, artist: String) async -> [LyricsCandidate] {
        await lyricsService.searchCandidates(
            title: title, artist: artist, durationMs: nowPlaying?.durationMs
        )
    }

    /// Saves a manual override for the current track and reloads its lyrics.
    func applyLyricsOverride(_ result: LyricsFetchResult, providerName: String) {
        guard let state = nowPlaying else { return }
        lyricsService.setOverride(result, providerName: providerName, for: state)
        retryLyrics()
    }

    /// Drops the current track's manual override and refetches automatically.
    func clearLyricsOverride() {
        guard let state = nowPlaying else { return }
        lyricsService.clearOverride(for: state)
        retryLyrics()
    }

    /// Applies a new global lyric timing offset immediately.
    func setLyricOffset(_ ms: Int) {
        let normalized = LyricOffset.normalize(ms)
        UserDefaults.standard.set(normalized, forKey: LyricOffset.storageKey)
        syncEngine.offsetMs = normalized
        syncEngine.tick()
    }

    /// Applies the translation-display toggle and refreshes the Live Activity.
    func setShowTranslation(_ show: Bool) {
        UserDefaults.standard.set(show, forKey: Self.showTranslationKey)
        syncEngine.tick()
    }

    /// Applies the romanization-display toggle and refreshes the current line.
    func setShowRomanization(_ show: Bool) {
        UserDefaults.standard.set(show, forKey: Self.showRomanizationKey)
        syncEngine.tick()
    }

    /// Turns the Picture-in-Picture floating lyrics window on or off.
    func setPiPLyricsEnabled(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: Self.pipLyricsEnabledKey)
#if os(iOS)
        if enabled {
            startPiP()
        } else {
            pipLyrics.stop()
        }
#endif
    }

    /// Applies the single-line / two-line floating lyrics mode.
    func setPiPSingleLine(_ singleLine: Bool) {
        UserDefaults.standard.set(singleLine, forKey: Self.pipSingleLineKey)
        syncLiveActivity()
    }

#if os(iOS)
    private var pipLyricsEnabled: Bool {
        UserDefaults.standard.object(forKey: Self.pipLyricsEnabledKey) as? Bool ?? false
    }

    private func currentPiPContent() -> PiPLyricsContent {
        let showTranslation = UserDefaults.standard.object(forKey: Self.showTranslationKey) as? Bool ?? true
        let singleLine = UserDefaults.standard.bool(forKey: Self.pipSingleLineKey)
        return PiPLyricsContent.make(
            state: nowPlaying, position: position, showTranslation: showTranslation, singleLine: singleLine
        )
    }

    private func startPiP() {
        guard pipLyrics.start() else {
            UserDefaults.standard.set(false, forKey: Self.pipLyricsEnabledKey)
            return
        }
        pipLyrics.update(currentPiPContent())
    }
#endif

    func clearLyricsDiagnostics() {
        lyricsService.clearDiagnostics()
        lyricsDiagnostics = []
    }

    /// Called after importing a settings backup: re-read persisted settings
    /// that are mirrored into long-lived objects and refetch the current track.
    func reloadSettingsAfterImport() {
        syncEngine.offsetMs = LyricOffset.stored
        syncEngine.tick()
        clearLyricsCache()
        retryLyrics()
    }

    func clearLyricsCache() {
        lyricsService.clearCache()
    }

    /// All manual lyric overrides, for settings backup.
    func lyricsOverrides() -> [String: LyricsOverride] {
        lyricsService.allOverrides()
    }

    // MARK: Wiring

    private func wire() {
        coordinator.statePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in self?.handle(state) }
            .store(in: &cancellables)

        syncEngine.positionSubject
            .receive(on: DispatchQueue.main)
            .sink { [weak self] position in
                self?.position = position
                self?.syncLiveActivity()
            }
            .store(in: &cancellables)

        spotifyAuth.$isConnected
            .sink { [weak self] in self?.spotifyConnected = $0 }
            .store(in: &cancellables)
        spotifyAuth.$needsReconnect
            .sink { [weak self] in self?.spotifyNeedsReconnect = $0 }
            .store(in: &cancellables)
        spotifyAuth.$clientID
            .sink { [weak self] id in
                self?.spotifyClientID = id
                self?.spotifyHasClientID = id != nil
            }
            .store(in: &cancellables)
        spotifyAuth.$hasSavedClientID
            .sink { [weak self] saved in self?.spotifyHasSavedClientID = saved }
            .store(in: &cancellables)

#if os(iOS)
#if DEBUG
        if !DemoMode.isEnabled {
            appleSource.authStatusSubject
                .receive(on: DispatchQueue.main)
                .sink { [weak self] in self?.appleMusicAuth = $0 }
                .store(in: &cancellables)
        }
#else
        appleSource.authStatusSubject
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.appleMusicAuth = $0 }
            .store(in: &cancellables)
#endif
#endif
    }

    private func handle(_ state: NowPlayingState?) {
        nowPlaying = state
        syncEngine.apply(state)

        guard let state else {
            currentSignature = nil
            lyricsTask?.cancel()
            syncEngine.setLyrics([])
            lyricsState = .idle
            activeLyricsSourceDescription = nil
            attemptedLyricsProviders = []
            hasLyricsOverride = false
            return
        }

        let signature = LyricsMatcher.signature(
            title: state.title, artist: state.artist, durationMs: state.durationMs
        )
        if signature != currentSignature {
            currentSignature = signature
            fetchLyrics(for: state)
        }
        syncLiveActivity()
    }

    /// The controller's update policy dedupes the 500 ms ticks — only line
    /// changes and play/pause flips reach ActivityKit.
    private func syncLiveActivity() {
#if os(iOS)
        var hasSyncedLyrics = false
        if case .synced = lyricsState { hasSyncedLyrics = true }
        liveActivity.sync(state: nowPlaying, position: position, hasSyncedLyrics: hasSyncedLyrics)
        updateKeepAlive()
        if pipLyricsEnabled {
            pipLyrics.update(currentPiPContent())
        }
#endif
    }

    /// Deviation from CLAUDE.md §6 (owner's decision): Drive Mode now means
    /// "stay awake until toggled off", not "awake only while an activity is
    /// up" — pauses of any length (parking, calls, coffee stops) must survive
    /// without reopening the app, because a suspended app can neither detect
    /// the resume nor re-request the activity from the background. Battery
    /// cost stays opt-in; the CarPlay automation (README) turns Drive Mode
    /// off when leaving the car.
    private func updateKeepAlive() {
#if os(iOS)
        let shouldRun = driveMode
        if shouldRun && !backgroundKeeper.isRunning {
            do {
                try backgroundKeeper.start()
            } catch {
                driveMode = false
                errorMessage = String(localized: "Drive Mode needs location access to stay alive in the background. Allow it for DriveVerse in Settings → Privacy → Location Services.", locale: AppLanguage.currentLocale)
            }
        } else if !shouldRun && backgroundKeeper.isRunning {
            backgroundKeeper.stop()
        }
#endif
    }

    private func fetchLyrics(for state: NowPlayingState) {
        lyricsTask?.cancel()
        syncEngine.setLyrics([])
        lyricsState = .loading
        activeLyricsSourceDescription = nil
        attemptedLyricsProviders = []
        hasLyricsOverride = false

#if DEBUG
        if DemoMode.isEnabled {
            let lines = LRCParser.parse(DemoMode.lrc).map {
                LRCLine(timeMs: $0.timeMs, text: Transliterator.latinized($0.text))
            }
            lyricsState = .synced(lines)
            syncEngine.setLyrics(lines)
            return
        }
#endif

        lyricsTask = Task { [weak self] in
            guard let self else { return }
            let outcome = await self.lyricsService.fetchOutcome(for: state)
            guard !Task.isCancelled else { return }

            self.activeLyricsSourceDescription = outcome.result == .notFound ? nil : outcome.sourceDescription
            self.attemptedLyricsProviders = outcome.attemptedProviders
            self.hasLyricsOverride = outcome.isManualOverride
            self.lyricsDiagnostics = self.lyricsService.diagnosticsSnapshot()

            switch outcome.result {
            case .synced(let doc):
                // Japanese lyrics stay Japanese as a whole: a pure-kana line
                // has no Han, so per-line latinization would turn it into
                // rōmaji. Chinese lines are already kept by Transliterator.
                let preserveJapanese = Transliterator.containsJapaneseKana(doc.lrc)
                let lines = LRCParser.parse(
                    doc.lrc, translationRaw: doc.translation, romanizationRaw: doc.romanization
                ).map { line -> LRCLine in
                    let displayText = preserveJapanese ? line.text : Transliterator.latinized(line.text)
                    // Provider romanization first; otherwise fall back to local
                    // transliteration when the displayed text is non-Latin
                    // (pinyin for Chinese, romaji for Japanese).
                    let romanization: String? = line.romanization ?? (
                        Transliterator.containsNonLatin(displayText)
                            ? Transliterator.romanized(displayText)
                            : nil
                    )
                    return LRCLine(
                        timeMs: line.timeMs,
                        text: displayText,
                        translation: line.translation.map {
                            preserveJapanese ? $0 : Transliterator.latinized($0)
                        },
                        romanization: romanization
                    )
                }
                if lines.isEmpty {
                    self.lyricsState = .notFound
                } else {
                    self.lyricsState = .synced(lines)
                    self.syncEngine.setLyrics(lines)
                }
            case .plain(let text):
                let displayedText = Transliterator.containsJapaneseKana(text)
                    ? text
                    : Transliterator.latinized(text)
                self.lyricsState = .plain(displayedText)
            case .instrumental:
                self.lyricsState = .instrumental
            case .notFound:
                self.lyricsState = .notFound
            }
            self.syncLiveActivity()
        }
    }
}
