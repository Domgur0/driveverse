import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.locale) private var locale
    @AppStorage(AppModel.pollIntervalKey) private var pollInterval: Double = 5
    @AppStorage(AppLanguage.storageKey) private var appLanguage: AppLanguage = .system
    @State private var cacheCleared = false
    @State private var cacheResetTask: Task<Void, Never>?
    @State private var spotifyWebCookie = SpotifyWebCookieStore().load() ?? ""
    @State private var isVerifyingToken = false
    @State private var tokenStatus: (message: String, isSuccess: Bool)?
    @State private var providerOrder: [LyricsProvider] = LyricsProviderSettings.loadPriority()
    @State private var providerEnabledMap: [LyricsProvider: Bool] = LyricsProviderSettings.loadEnabledMap()
    @State private var isParallelSearch: Bool = LyricsProviderSettings.isParallelSearchEnabled()
    @AppStorage(LyricOffset.storageKey) private var lyricOffsetMs: Int = 0
    @AppStorage(AppModel.showTranslationKey) private var showTranslation: Bool = true
    @AppStorage(AppModel.showRomanizationKey) private var showRomanization: Bool = false
    @AppStorage(AppModel.pipLyricsEnabledKey) private var pipLyricsEnabled: Bool = false
    @State private var spicyKey = SpicyLyricsKeyStore().load() ?? ""
    @State private var exportDocument: SettingsBackupDocument?
    @State private var isExporting = false
    @State private var isImportingBackup = false
    @State private var backupMessage: (text: String, isSuccess: Bool)?

    var body: some View {
        Form {
            Section {
                Picker("Language", selection: $appLanguage) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(language.displayName).tag(language)
                    }
                }
            } header: {
                Text("Language")
            } footer: {
                Text("Applies to the DriveVerse interface. System permission prompts and Siri shortcuts follow the system language.")
            }

            Section {
                Picker("Preferred source", selection: pinBinding) {
                    ForEach(SourcePin.allCases) { pin in
                        Text(LocalizedStringKey(pin.displayName)).tag(pin)
                    }
                }
            } header: {
                Text("Source")
            } footer: {
                Text("Automatic prefers Apple Music whenever it's playing (local, exact position), otherwise Spotify. Pin a source to ignore the other.")
            }

            Section {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Lyric timing offset")
                        Spacer()
                        Text(offsetLabel)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Slider(
                        value: Binding(
                            get: { Double(lyricOffsetMs) },
                            set: { newValue in
                                let ms = LyricOffset.normalize(Int(newValue.rounded()))
                                lyricOffsetMs = ms
                                model.setLyricOffset(ms)
                            }
                        ),
                        in: Double(LyricOffset.minMs)...Double(LyricOffset.maxMs),
                        step: Double(LyricOffset.stepMs)
                    )
                    Button("Reset offset") {
                        lyricOffsetMs = 0
                        model.setLyricOffset(0)
                    }
                    .font(.footnote)
                }
                Toggle("Show lyric translation", isOn: Binding(
                    get: { showTranslation },
                    set: { newValue in
                        showTranslation = newValue
                        model.setShowTranslation(newValue)
                    }
                ))
                Toggle("Show lyric romanization", isOn: Binding(
                    get: { showRomanization },
                    set: { newValue in
                        showRomanization = newValue
                        model.setShowRomanization(newValue)
                    }
                ))
                Toggle("Floating lyrics (Picture in Picture)", isOn: Binding(
                    get: { pipLyricsEnabled },
                    set: { newValue in
                        pipLyricsEnabled = newValue
                        model.setPiPLyricsEnabled(newValue)
                    }
                ))
            } header: {
                Text("Lyrics playback")
            } footer: {
                Text("Positive offset makes lyrics appear earlier, negative later — handy when a source's timing drifts or the device adds delay. Translations appear as a secondary line when the provider returns one. Floating lyrics shows the current line and its translation in a Picture-in-Picture window over other apps; closing that window turns it off. It uses the audio background mode to keep running.")
            }

            Section {
                ForEach(Array(providerOrder.enumerated()), id: \.element.id) { index, provider in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("\(index + 1).")
                                .font(.headline)
                                .foregroundStyle(.secondary)
                                .frame(width: 24, alignment: .leading)
                            Text(LocalizedStringKey(provider.displayName))
                                .font(.headline)
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { providerEnabledMap[provider] ?? true },
                                set: { newValue in
                                    providerEnabledMap[provider] = newValue
                                    LyricsProviderSettings.saveEnabledMap(providerEnabledMap)
                                    model.clearLyricsCache()
                                    model.retryLyrics()
                                }
                            ))
                            .labelsHidden()

                            Button {
                                moveProvider(from: index, to: index - 1)
                            } label: {
                                Image(systemName: "arrow.up.circle")
                                    .imageScale(.large)
                            }
                            .buttonStyle(.plain)
                            .disabled(index == 0)

                            Button {
                                moveProvider(from: index, to: index + 1)
                            } label: {
                                Image(systemName: "arrow.down.circle")
                                    .imageScale(.large)
                            }
                            .buttonStyle(.plain)
                            .disabled(index == providerOrder.count - 1)
                        }

                        Text(LocalizedStringKey(provider.statusDescription))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
                .onMove(perform: moveProviders)

                Toggle("Parallel Racing (Fastest & Best Synced)", isOn: Binding(
                    get: { isParallelSearch },
                    set: { newValue in
                        isParallelSearch = newValue
                        LyricsProviderSettings.setParallelSearchEnabled(newValue)
                        model.clearLyricsCache()
                        model.retryLyrics()
                    }
                ))

                Button("Reset Provider Priority to Default") {
                    providerOrder = LyricsProvider.defaultPriority
                    LyricsProviderSettings.savePriority(providerOrder)
                    providerEnabledMap = Dictionary(uniqueKeysWithValues: LyricsProvider.allCases.map { ($0, true) })
                    LyricsProviderSettings.saveEnabledMap(providerEnabledMap)
                    model.clearLyricsCache()
                    model.retryLyrics()
                }

                NavigationLink("Lyrics diagnostics") {
                    LyricsDiagnosticsView()
                }
            } header: {
                Text("Lyrics Providers")
            } footer: {
                Text("Providers are listed in search order. Tap Edit to drag-reorder, or use the arrow buttons. When Parallel Racing is on, all enabled network providers are queried together — the highest-priority provider that returns synced lyrics wins, and rate-limited sources are only used as a fallback. When it is off, providers are queried one at a time in this order.")
            }

            Section {
                VStack(alignment: .leading) {
                    HStack {
                        Text("Poll interval")
                        Spacer()
                        Text("\(Int(pollInterval)) s")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Slider(value: $pollInterval, in: 3...10, step: 1)
                }
                if model.spotifyConnected {
                    Button("Disconnect Spotify", role: .destructive) {
                        model.disconnectSpotify()
                    }
                }
            } header: {
                Text("Spotify")
            } footer: {
                Text("How often DriveVerse asks Spotify what's playing. Lower is snappier; higher saves battery and API quota. Between reports, lyric timing is extrapolated locally.")
            }

            Section {
                SecureField("Spotify Web Token (Bearer BQ...) or sp_dc", text: $spotifyWebCookie)
#if os(iOS)
                    .textInputAutocapitalization(.never)
#endif
                    .autocorrectionDisabled()
                HStack {
                    Button(isVerifyingToken ? "Verifying…" : "Save & Verify Token") {
                        let clean = spotifyWebCookie.trimmingCharacters(in: .whitespacesAndNewlines)
                        SpotifyWebCookieStore().save(clean)
                        model.clearLyricsCache()
                        model.retryLyrics()

                        isVerifyingToken = true
                        Task {
                            let result = await SpotifyColorLyricsClient().verifyToken(input: clean)
                            await MainActor.run {
                                isVerifyingToken = false
                                switch result {
                                case .valid(let name):
                                    tokenStatus = (String(localized: "Token valid — signed in as \(name).", locale: locale), true)
                                case .expired:
                                    tokenStatus = (String(localized: "Token expired — Spotify Web tokens last about an hour. Grab a fresh one from open.spotify.com DevTools.", locale: locale), false)
                                case .invalid:
                                    tokenStatus = (String(localized: "Token invalid or not accepted. If you pasted sp_dc, a Web Player bearer token may be required.", locale: locale), false)
                                case .networkError:
                                    tokenStatus = (String(localized: "Network error while verifying the token.", locale: locale), false)
                                }
                            }
                        }
                    }
                    .disabled(spotifyWebCookie.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isVerifyingToken)

                    if isVerifyingToken {
                        Spacer()
                        ProgressView()
                    }
                }

                if let tokenStatus {
                    Label(tokenStatus.message, systemImage: tokenStatus.isSuccess ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(tokenStatus.isSuccess ? .green : .red)
                        .font(.footnote)
                }

                Button("Delete Spotify lyrics credentials", role: .destructive) {
                    SpotifyWebCookieStore().clear()
                    spotifyWebCookie = ""
                    tokenStatus = nil
                    model.clearLyricsCache()
                    model.retryLyrics()
                }
                .disabled(spotifyWebCookie.isEmpty)
            } header: {
                Text("Spotify Web Player (Lyrics)")
            } footer: {
                Text("Optional. Paste a Spotify Web Player bearer token (starts with BQ…) or an sp_dc cookie to read Spotify's own synced lyrics. Bearer tokens expire after about an hour. Save & Verify checks the token before it is used.")
            }

            Section {
                SecureField("Spicy Lyrics client key (sl_pk…)", text: $spicyKey)
#if os(iOS)
                    .textInputAutocapitalization(.never)
#endif
                    .autocorrectionDisabled()
                HStack {
                    Button("Save key") {
                        let clean = spicyKey.trimmingCharacters(in: .whitespacesAndNewlines)
                        SpicyLyricsKeyStore().save(clean)
                        model.clearLyricsCache()
                        model.retryLyrics()
                    }
                    .disabled(spicyKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    Spacer()

                    if !spicyKey.isEmpty {
                        Button("Delete key", role: .destructive) {
                            SpicyLyricsKeyStore().clear()
                            spicyKey = ""
                            model.clearLyricsCache()
                            model.retryLyrics()
                        }
                    }
                }
            } header: {
                Text("Spicy Lyrics (Optional)")
            } footer: {
                Text("Spicy Lyrics needs your own client key (starts with sl_pk…), created at developers.spicylyrics.org. Without a key the provider is skipped.")
            }

            Section {
                Button("Clear lyrics cache") {
                    model.clearLyricsCache()
                    cacheCleared = true
                    cacheResetTask?.cancel()
                    cacheResetTask = Task {
                        try? await Task.sleep(for: .seconds(2))
                        guard !Task.isCancelled else { return }
                        cacheCleared = false
                    }
                }
                if cacheCleared {
                    Label("Cache cleared", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
            } header: {
                Text("Lyrics")
            } footer: {
                Text("Lyrics are fetched from the enabled providers and cached on this device for at most 30 days.")
            }

            Section {
                NavigationLink("Start automatically with CarPlay") {
                    DriveModeGuideView()
                }
            } header: {
                Text("Drive Mode & battery")
            } footer: {
                Text("Drive Mode keeps DriveVerse awake in the background using a low-power location session, so lyrics keep updating on CarPlay and the lock screen while you drive. Locations are discarded immediately and never stored. It uses extra battery, so it's opt-in. This approach is fine for a personal sideloaded app but would not pass App Store review.")
            }

            Section {
                LabeledContent("Version") {
                    Text(versionString)
                        .foregroundStyle(.secondary)
                }
                Link("Lyrics by LRCLIB", destination: URL(string: "https://lrclib.net")!)
                Link("Source on GitHub", destination: URL(string: "https://github.com/praveetgupta/driveverse")!)
            } header: {
                Text("About")
            } footer: {
                Text("DriveVerse is a personal-use app. Lyrics are fetched from third-party sources for private, non-commercial display. Do not distribute this app without licensed lyrics providers.")
            }

            Section {
                Button("Export settings") {
                    if let data = SettingsBackup.export(overrides: model.lyricsOverrides()) {
                        exportDocument = SettingsBackupDocument(text: String(decoding: data, as: UTF8.self))
                        isExporting = true
                    }
                }
                Button("Import settings") {
                    isImportingBackup = true
                }
                if let backupMessage {
                    Label(backupMessage.text, systemImage: backupMessage.isSuccess ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(backupMessage.isSuccess ? .green : .red)
                        .font(.footnote)
                }
            } header: {
                Text("Backup")
            } footer: {
                Text("Exports lyric source order and switches, language, timing offset, translation setting and manual lyric overrides. Credentials (Spotify login, sp_dc token) are never exported.")
            }
        }
        .scrollContentBackground(.hidden)
        .background { NightBackground() }
        .navigationTitle("Settings")
        .fileExporter(
            isPresented: $isExporting,
            document: exportDocument,
            contentType: .json,
            defaultFilename: SettingsBackup.defaultFilename
        ) { result in
            if case .failure(let error) = result {
                backupMessage = (error.localizedDescription, false)
            }
        }
        .fileImporter(isPresented: $isImportingBackup, allowedContentTypes: [.json]) { result in
            handleImportBackup(result)
        }
#if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                EditButton()
            }
        }
#endif
    }

    private var versionString: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(version) (\(build))"
    }

    private var pinBinding: Binding<SourcePin> {
        Binding(get: { model.sourcePin }, set: { model.sourcePin = $0 })
    }

    private var offsetLabel: String {
        String(format: "%+.2f s", Double(lyricOffsetMs) / 1000)
    }

    private func handleImportBackup(_ result: Result<URL, Error>) {
        switch result {
        case .failure(let error):
            backupMessage = (error.localizedDescription, false)
        case .success(let url):
            let scoped = url.startAccessingSecurityScopedResource()
            defer {
                if scoped { url.stopAccessingSecurityScopedResource() }
            }
            guard let data = try? Data(contentsOf: url) else {
                backupMessage = (String(localized: "Couldn't read the backup file.", locale: locale), false)
                return
            }
            let ok = SettingsBackup.importBackup(data, overrideStore: LyricsOverrideStore())
            if ok {
                providerOrder = LyricsProviderSettings.loadPriority()
                providerEnabledMap = LyricsProviderSettings.loadEnabledMap()
                isParallelSearch = LyricsProviderSettings.isParallelSearchEnabled()
                lyricOffsetMs = LyricOffset.stored
                showTranslation = UserDefaults.standard.object(forKey: AppModel.showTranslationKey) as? Bool ?? true
                model.reloadSettingsAfterImport()
                backupMessage = (String(localized: "Settings imported.", locale: locale), true)
            } else {
                backupMessage = (String(localized: "This backup file isn't valid.", locale: locale), false)
            }
        }
    }

    private func moveProvider(from sourceIndex: Int, to destinationIndex: Int) {
        guard providerOrder.indices.contains(sourceIndex),
              providerOrder.indices.contains(destinationIndex) else { return }
        providerOrder.swapAt(sourceIndex, destinationIndex)
        LyricsProviderSettings.savePriority(providerOrder)
        model.clearLyricsCache()
        model.retryLyrics()
    }

    /// Drag-and-drop reorder from the Edit mode of the providers list.
    private func moveProviders(from source: IndexSet, to destination: Int) {
        providerOrder.move(fromOffsets: source, toOffset: destination)
        LyricsProviderSettings.savePriority(providerOrder)
        model.clearLyricsCache()
        model.retryLyrics()
    }
}
