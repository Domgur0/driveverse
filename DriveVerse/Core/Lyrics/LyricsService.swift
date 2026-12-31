import Foundation

/// Orchestrates lyrics lookup across prioritized providers with disk caching.
final class LyricsService {
    private let client: LRCLIBClient
    private let kugouClient: KugouLyricsClient
    private let qqMusicClient: QQMusicLyricsClient
    private let lyricsPlusClient: LyricsPlusClient
    private let localClient: LocalLRCClient
    private let fallbackClient: BetterLyricsClient
    private let netEaseClient: NetEaseLyricsClient
    private let spotifyLyricsClient: SpotifyColorLyricsClient
    private let musixmatchClient: MusixmatchLyricsClient
    private let amllClient: AmllLyricsClient
    private let spicyClient: SpicyLyricsClient
    private let cache: LyricsCache
    private let overrideStore: LyricsOverrideStore
    private let diagnostics: LyricsDiagnosticsStore

    init(
        client: LRCLIBClient = LRCLIBClient(),
        kugouClient: KugouLyricsClient = KugouLyricsClient(),
        qqMusicClient: QQMusicLyricsClient = QQMusicLyricsClient(),
        lyricsPlusClient: LyricsPlusClient = LyricsPlusClient(),
        localClient: LocalLRCClient = LocalLRCClient(),
        fallbackClient: BetterLyricsClient = BetterLyricsClient(),
        netEaseClient: NetEaseLyricsClient = NetEaseLyricsClient(),
        spotifyLyricsClient: SpotifyColorLyricsClient = SpotifyColorLyricsClient(),
        cache: LyricsCache = LyricsCache(),
        overrideStore: LyricsOverrideStore = LyricsOverrideStore(),
        musixmatchClient: MusixmatchLyricsClient = MusixmatchLyricsClient(),
        amllClient: AmllLyricsClient = AmllLyricsClient(),
        spicyClient: SpicyLyricsClient = SpicyLyricsClient(),
        diagnostics: LyricsDiagnosticsStore = .shared
    ) {
        self.client = client
        self.kugouClient = kugouClient
        self.qqMusicClient = qqMusicClient
        self.lyricsPlusClient = lyricsPlusClient
        self.localClient = localClient
        self.fallbackClient = fallbackClient
        self.netEaseClient = netEaseClient
        self.spotifyLyricsClient = spotifyLyricsClient
        self.musixmatchClient = musixmatchClient
        self.amllClient = amllClient
        self.spicyClient = spicyClient
        self.cache = cache
        self.overrideStore = overrideStore
        self.diagnostics = diagnostics
    }

    /// Fetches lyrics with detailed outcome information (provider provenance and attempt history).
    func fetchOutcome(
        for state: NowPlayingState,
        overrideOrder: [LyricsProvider]? = nil
    ) async -> LyricsFetchOutcome {
        let signature = LyricsMatcher.signature(
            title: state.title, artist: state.artist, durationMs: state.durationMs
        )

        // 0. A manual per-track override wins over cache and every provider.
        if let manual = overrideStore.override(for: signature) {
            return LyricsFetchOutcome(
                result: manual.result,
                provider: nil,
                sourceDescription: manual.providerName,
                attemptedProviders: [],
                isManualOverride: true
            )
        }

        // 1. Check local disk cache
        if let hit = cache.lookup(signature: signature) {
            return LyricsFetchOutcome(
                result: hit,
                provider: nil,
                sourceDescription: String(localized: "Cache", locale: AppLanguage.currentLocale),
                attemptedProviders: []
            )
        }

        // 2. Determine provider order (user customized or default)
        let order = overrideOrder ?? LyricsProviderSettings.loadEffectiveOrder()
        guard !order.isEmpty else {
            return LyricsFetchOutcome(
                result: .notFound,
                provider: nil,
                sourceDescription: "Not found",
                attemptedProviders: []
            )
        }

        // 3. Check offline files first if enabled (instant 0 ms disk read)
        if order.contains(.local) {
            if let localHit = await fetchWithCleaning(from: .local, for: state), localHit != .notFound {
                cache.store(localHit, signature: signature)
                return LyricsFetchOutcome(
                    result: localHit,
                    provider: .local,
                    sourceDescription: LyricsProvider.local.badgeName,
                    attemptedProviders: [.local]
                )
            }
        }

        // 4. Use parallel race mode when active and not explicitly overridden for sequential tests
        let useParallel = overrideOrder == nil && LyricsProviderSettings.isParallelSearchEnabled()
        if useParallel {
            return await fetchOutcomeParallel(for: state, order: order, signature: signature)
        } else {
            return await fetchOutcomeSequential(for: state, order: order, signature: signature)
        }
    }

    /// Concurrent race: queries enabled network providers with tiered rate-limit protection.
    /// Fast and generous providers (QQ Music, Kugou, LyricsPlus) are queried in Tier 1.
    /// Rate-limited / restricted services (LRCLIB, NetEase, BetterLyrics, Spotify) are queried
    /// in Tier 2 as fallbacks only if Tier 1 misses synced lyrics.
    private func fetchOutcomeParallel(
        for state: NowPlayingState,
        order: [LyricsProvider],
        signature: String
    ) async -> LyricsFetchOutcome {
        let providersToQuery = order.filter { $0 != .local }
        guard !providersToQuery.isEmpty else {
            return LyricsFetchOutcome(result: .notFound, provider: nil, sourceDescription: "Not found", attemptedProviders: order)
        }

        var results: [LyricsProvider: LyricsFetchResult] = [:]
        var attempted: [LyricsProvider] = order.contains(.local) ? [.local] : []

        // Tier 1: Generous / public providers (unrestricted, fast)
        let tier1Providers = providersToQuery.filter { !$0.isRateLimitedOrRestricted }
        // Tier 2: Rate-limited / quota-restricted / anti-scraping providers (fallback only)
        let tier2Providers = providersToQuery.filter { $0.isRateLimitedOrRestricted }

        // Query a set of providers concurrently
        func raceProviders(_ targets: [LyricsProvider]) async -> Bool {
            guard !targets.isEmpty else { return false }
            return await withTaskGroup(of: (LyricsProvider, LyricsFetchResult?).self) { group in
                for provider in targets {
                    group.addTask {
                        let res = await self.fetchWithCleaning(from: provider, for: state)
                        return (provider, res)
                    }
                }

                var foundSynced = false
                while let (provider, res) = await group.next() {
                    attempted.append(provider)
                    if let res, res != .notFound {
                        results[provider] = res
                        if case .synced = res {
                            foundSynced = true
                            // If the top provider in targets returned synced lyrics, we can stop immediately
                            if provider == targets.first {
                                group.cancelAll()
                                break
                            }
                        }
                    }
                }
                return foundSynced
            }
        }

        // 1. Run Tier 1
        let tier1FoundSynced = await raceProviders(tier1Providers)

        // If Tier 1 found synced lyrics, select the highest priority one and return immediately!
        // Tier 2 (rate-limited APIs) won't be queried at all, protecting API limits.
        if tier1FoundSynced {
            for provider in order where !provider.isRateLimitedOrRestricted {
                if let res = results[provider], case .synced = res {
                    cache.store(res, signature: signature)
                    return LyricsFetchOutcome(
                        result: res,
                        provider: provider,
                        sourceDescription: provider.badgeName,
                        attemptedProviders: attempted
                    )
                }
            }
        }

        // 2. If Tier 1 did not find synced lyrics, query Tier 2 as fallback
        if !tier2Providers.isEmpty {
            _ = await raceProviders(tier2Providers)
        }

        // 3. Pick the best synced result across all attempted providers in user-configured priority order
        for provider in order {
            if let res = results[provider], case .synced = res {
                cache.store(res, signature: signature)
                return LyricsFetchOutcome(
                    result: res,
                    provider: provider,
                    sourceDescription: provider.badgeName,
                    attemptedProviders: attempted
                )
            }
        }

        // 4. Fall back to best plain lyrics across all attempted providers in priority order
        for provider in order {
            if let res = results[provider] {
                cache.store(res, signature: signature)
                return LyricsFetchOutcome(
                    result: res,
                    provider: provider,
                    sourceDescription: provider.badgeName,
                    attemptedProviders: attempted
                )
            }
        }

        return LyricsFetchOutcome(
            result: .notFound,
            provider: nil,
            sourceDescription: "Not found",
            attemptedProviders: attempted
        )
    }

    /// Sequential fallback mode: queries providers in strict configured order.
    private func fetchOutcomeSequential(
        for state: NowPlayingState,
        order: [LyricsProvider],
        signature: String
    ) async -> LyricsFetchOutcome {
        var attempted: [LyricsProvider] = []
        for provider in order {
            attempted.append(provider)
            let candidate = await fetchWithCleaning(from: provider, for: state)
            if let candidate, candidate != .notFound {
                cache.store(candidate, signature: signature)
                return LyricsFetchOutcome(
                    result: candidate,
                    provider: provider,
                    sourceDescription: provider.badgeName,
                    attemptedProviders: attempted
                )
            }
        }

        return LyricsFetchOutcome(
            result: .notFound,
            provider: nil,
            sourceDescription: "Not found",
            attemptedProviders: attempted
        )
    }

    /// Backward-compatible entry point for tests and callers expecting plain `LyricsFetchResult`.
    func lyrics(for state: NowPlayingState) async throws -> LyricsFetchResult {
        let outcome = await fetchOutcome(for: state)
        return outcome.result
    }

    func clearCache() {
        cache.clear()
    }

    // MARK: - Manual overrides

    func override(for state: NowPlayingState) -> LyricsOverride? {
        overrideStore.override(for: signature(for: state))
    }

    func setOverride(_ result: LyricsFetchResult, providerName: String, for state: NowPlayingState) {
        overrideStore.set(
            LyricsOverride(result: result, providerName: providerName, savedAt: Date()),
            for: signature(for: state)
        )
    }

    func clearOverride(for state: NowPlayingState) {
        overrideStore.remove(for: signature(for: state))
    }

    func allOverrides() -> [String: LyricsOverride] {
        overrideStore.all()
    }

    func replaceOverrides(_ map: [String: LyricsOverride]) {
        overrideStore.replaceAll(map)
    }

    private func signature(for state: NowPlayingState) -> String {
        LyricsMatcher.signature(title: state.title, artist: state.artist, durationMs: state.durationMs)
    }

    // MARK: - Manual search

    /// Queries every enabled network provider for a manual correction.
    /// Results come back in the user's effective provider order; misses are dropped.
    func searchCandidates(title: String, artist: String, durationMs: Int?) async -> [LyricsCandidate] {
        let order = LyricsProviderSettings.loadEffectiveOrder().filter { $0 != .local }
        guard !order.isEmpty else { return [] }
        let state = NowPlayingState(
            title: title, artist: artist, album: nil, durationMs: durationMs,
            positionMs: 0, isPlaying: false, source: .appleMusic, capturedAt: Date()
        )
        return await withTaskGroup(of: (LyricsProvider, LyricsFetchResult?).self) { group in
            for provider in order {
                group.addTask { [weak self] in
                    guard let self else { return (provider, nil) }
                    return (provider, await self.fetchWithCleaning(from: provider, for: state))
                }
            }
            var results: [LyricsProvider: LyricsFetchResult] = [:]
            for await (provider, result) in group {
                if let result, result != .notFound {
                    results[provider] = result
                }
            }
            return order.compactMap { provider in
                results[provider].map { LyricsCandidate(provider: provider, result: $0) }
            }
        }
    }

    // MARK: - Individual provider fetchers with smart query cleaning

    private func fetchWithCleaning(from provider: LyricsProvider, for state: NowPlayingState) async -> LyricsFetchResult? {
        let started = Date()
        // Try the original title/artist, then Traditional→Simplified variants,
        // and for each also the bracket/feat./dash-cleaned form.
        do {
            for variant in LyricsMatcher.searchVariants(title: state.title, artist: state.artist) {
                let direct = try await fetchDirect(from: provider, title: variant.title, artist: variant.artist, state: state)
                if direct != .notFound {
                    record(provider, state, .found, nil, started)
                    return direct
                }
                let cleanedTitle = LyricsMatcher.cleanTitleForSearch(variant.title)
                let cleanedArtist = LyricsMatcher.cleanArtistForSearch(variant.artist)
                if cleanedTitle != variant.title || cleanedArtist != variant.artist {
                    let cleanedHit = try await fetchDirect(from: provider, title: cleanedTitle, artist: cleanedArtist, state: state)
                    if cleanedHit != .notFound {
                        record(provider, state, .found, nil, started)
                        return cleanedHit
                    }
                }
            }
        } catch is CancellationError {
            return .notFound
        } catch {
            if Task.isCancelled { return .notFound }
            record(provider, state, .failed, describe(error), started)
            return .notFound
        }

        record(provider, state, .notFound, nil, started)
        return .notFound
    }

    // MARK: - Diagnostics

    func diagnosticsSnapshot() -> [LyricsProviderAttempt] {
        diagnostics.snapshot()
    }

    func clearDiagnostics() {
        diagnostics.clear()
    }

    private func record(
        _ provider: LyricsProvider,
        _ state: NowPlayingState,
        _ outcome: LyricsProviderAttempt.Outcome,
        _ detail: String?,
        _ started: Date
    ) {
        diagnostics.record(LyricsProviderAttempt(
            provider: provider,
            title: state.title,
            artist: state.artist,
            outcome: outcome,
            detail: detail,
            durationMs: max(0, Int(Date().timeIntervalSince(started) * 1000))
        ))
    }

    private func describe(_ error: Error) -> String {
        if let urlError = error as? URLError {
            return "URLError \(urlError.code.rawValue): \(urlError.localizedDescription)"
        }
        if let localized = error as? LocalizedError, let description = localized.errorDescription {
            return description
        }
        return error.localizedDescription
    }

    private func fetchDirect(
        from provider: LyricsProvider,
        title: String,
        artist: String,
        state: NowPlayingState
    ) async throws -> LyricsFetchResult {
        switch provider {
        case .local:
            return localClient.fetchLyrics(title: title, artist: artist)

        case .lyricsPlus:
            return try await lyricsPlusClient.fetchLyrics(
                title: title,
                artist: artist,
                durationMs: state.durationMs
            )

        case .kugou:
            return try await kugouClient.fetchLyrics(
                title: title,
                artist: artist,
                durationMs: state.durationMs
            )

        case .qqMusic:
            return try await qqMusicClient.fetchLyrics(
                title: title,
                artist: artist
            )

        case .lrclib:
            return try await client.fetchLyrics(
                title: title,
                artist: artist,
                album: state.album,
                durationMs: state.durationMs
            )

        case .spotify:
            return try await spotifyLyricsClient.fetchLyrics(
                trackID: state.spotifyTrackID,
                title: title,
                artist: artist
            )

        case .betterLyrics:
            return try await fallbackClient.fetchLyrics(
                title: title,
                artist: artist,
                album: state.album,
                durationMs: state.durationMs
            )

        case .netEase:
            return try await netEaseClient.fetchLyrics(
                title: title,
                artist: artist,
                durationMs: state.durationMs
            )

        case .musixmatch:
            return try await musixmatchClient.fetchLyrics(
                title: title,
                artist: artist,
                durationMs: state.durationMs
            )

        case .amll:
            return try await amllClient.fetchLyrics(
                spotifyTrackID: state.spotifyTrackID
            )

        case .spicy:
            return try await spicyClient.fetchLyrics(
                title: title,
                artist: artist,
                album: state.album,
                durationMs: state.durationMs
            )
        }
    }
}

/// One manual-search result: a provider plus the lyrics it returned.
struct LyricsCandidate: Identifiable, Equatable {
    let provider: LyricsProvider
    let result: LyricsFetchResult

    var id: String { provider.rawValue }

    /// First couple of lyric lines, for the result list.
    var preview: String {
        switch result {
        case .synced(let doc):
            let lines = LRCParser.parse(doc.lrc).prefix(2).map(\.text)
            return lines.isEmpty ? "…" : lines.joined(separator: " / ")
        case .plain(let text):
            let lines = text.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
                .prefix(2)
            return lines.isEmpty ? "…" : lines.joined(separator: " / ")
        case .instrumental:
            return String(localized: "Instrumental", locale: AppLanguage.currentLocale)
        case .notFound:
            return ""
        }
    }
}
