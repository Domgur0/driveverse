import Foundation
import Testing
@testable import DriveVerse

@Suite(.serialized) struct LyricsProviderTests {
    @Test func defaultPriorityContainsAllCases() {
        let defaults = LyricsProvider.defaultPriority
        #expect(defaults.count == LyricsProvider.allCases.count)
        #expect(defaults.first == .qqMusic)
        #expect(defaults.contains(.kugou))
        #expect(defaults.contains(.lyricsPlus))
        #expect(defaults.contains(.lrclib))
        #expect(defaults.contains(.local))
        for p in LyricsProvider.allCases {
            #expect(defaults.contains(p))
        }
    }

    @Test func providerSettingsRoundTrip() {
        let customOrder: [LyricsProvider] = [
            .kugou, .qqMusic, .lrclib, .local, .spotify, .betterLyrics, .netEase, .lyricsPlus,
            .musixmatch, .amll, .spicy,
        ]
        LyricsProviderSettings.savePriority(customOrder)
        let loaded = LyricsProviderSettings.loadPriority()
        #expect(loaded == customOrder)

        var enabledMap = Dictionary(uniqueKeysWithValues: LyricsProvider.allCases.map { ($0, true) })
        enabledMap[.netEase] = false
        LyricsProviderSettings.saveEnabledMap(enabledMap)
        let loadedMap = LyricsProviderSettings.loadEnabledMap()
        #expect(loadedMap[.netEase] == false)
        #expect(loadedMap[.kugou] == true)

        let effective = LyricsProviderSettings.loadEffectiveOrder()
        #expect(!effective.contains(.netEase))
        #expect(effective.first == .kugou)

        LyricsProviderSettings.setParallelSearchEnabled(false)
        #expect(LyricsProviderSettings.isParallelSearchEnabled() == false)
        LyricsProviderSettings.setParallelSearchEnabled(true)
        #expect(LyricsProviderSettings.isParallelSearchEnabled() == true)

        // Restore defaults
        LyricsProviderSettings.savePriority(LyricsProvider.defaultPriority)
        LyricsProviderSettings.saveEnabledMap(Dictionary(uniqueKeysWithValues: LyricsProvider.allCases.map { ($0, true) }))
    }

    @Test func localLRCClientMatchesFile() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("driveverse-local-lrc-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        let lrcContent = "[00:01.00]DA☆DA☆DANCE DANG DENPA DANCE\n[00:05.00]Next line"
        let fileURL = tempDir.appendingPathComponent("DENPADANCE - 夜光性アミューズ.lrc")
        try? lrcContent.write(to: fileURL, atomically: true, encoding: .utf8)

        let client = LocalLRCClient(directory: tempDir)
        let result = client.fetchLyrics(title: "DENPADANCE", artist: "夜光性アミューズ")

        #expect(result == .synced(lrcContent))

        try? FileManager.default.removeItem(at: tempDir)
    }

    @Test func lyricsOutcomeProvenanceAndAttemptTracking() async {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("driveverse-provider-tests-\(UUID().uuidString)")
        let cache = LyricsCache(directory: dir)

        let state = NowPlayingState(
            title: "NonExistentTrack_123456",
            artist: "NonExistentArtist_123456",
            album: nil,
            durationMs: 180_000,
            positionMs: 0,
            isPlaying: true,
            source: .spotify,
            spotifyTrackID: nil,
            capturedAt: Date()
        )

        // Use the local provider against an empty directory so the test never
        // touches the network.
        let emptyDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("driveverse-local-empty-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: emptyDir, withIntermediateDirectories: true)
        let localService = LyricsService(
            localClient: LocalLRCClient(directory: emptyDir),
            cache: cache,
            overrideStore: LyricsOverrideStore(fileURL: dir.appendingPathComponent("overrides.json"))
        )

        let outcome = await localService.fetchOutcome(for: state, overrideOrder: [.local])
        #expect(outcome.result == .notFound)
        #expect(outcome.provider == nil)
        #expect(outcome.attemptedProviders == [.local])

        try? FileManager.default.removeItem(at: emptyDir)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test func cacheHitBypassesProvidersAndReportsCache() async {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("driveverse-cache-hit-tests-\(UUID().uuidString)")
        let cache = LyricsCache(directory: dir)

        let signature = LyricsMatcher.signature(title: "CachedSong", artist: "CachedArtist", durationMs: 200_000)
        cache.store(.synced("[00:05.00]Cached lyric"), signature: signature)

        let service = LyricsService(
            cache: cache,
            overrideStore: LyricsOverrideStore(fileURL: dir.appendingPathComponent("overrides.json"))
        )
        let state = NowPlayingState(
            title: "CachedSong",
            artist: "CachedArtist",
            album: nil,
            durationMs: 200_000,
            positionMs: 0,
            isPlaying: true,
            source: .appleMusic,
            capturedAt: Date()
        )

        let outcome = await service.fetchOutcome(for: state)
        #expect(outcome.result == .synced("[00:05.00]Cached lyric"))
        // The label is localized, so accept the English or Chinese form.
        #expect(["Cache", "缓存"].contains(outcome.sourceDescription))
        #expect(outcome.attemptedProviders.isEmpty)

        try? FileManager.default.removeItem(at: dir)
    }
}
