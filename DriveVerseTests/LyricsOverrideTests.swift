import Foundation
import Testing
@testable import DriveVerse

@Suite(.serialized) struct LyricsOverrideTests {
    private func makeState(title: String = "Song", artist: String = "Artist") -> NowPlayingState {
        NowPlayingState(
            title: title, artist: artist, album: nil, durationMs: 200_000,
            positionMs: 0, isPlaying: true, source: .spotify, capturedAt: Date()
        )
    }

    private func makeTempDir() -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("driveverse-override-tests-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func storeRoundTrip() {
        let dir = makeTempDir()
        let file = dir.appendingPathComponent("overrides.json")
        let store = LyricsOverrideStore(fileURL: file)
        let override = LyricsOverride(
            result: .synced("[00:01.00]Hi"), providerName: "QQ Music", savedAt: Date()
        )
        store.set(override, for: "sig")
        #expect(store.override(for: "sig")?.result == .synced("[00:01.00]Hi"))

        // A fresh instance reads the same file back.
        let reloaded = LyricsOverrideStore(fileURL: file)
        #expect(reloaded.override(for: "sig")?.providerName == "QQ Music")

        reloaded.remove(for: "sig")
        #expect(LyricsOverrideStore(fileURL: file).override(for: "sig") == nil)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test func overrideWinsOverCacheAndProviders() async {
        let dir = makeTempDir()
        let cache = LyricsCache(directory: dir.appendingPathComponent("cache"))
        let store = LyricsOverrideStore(fileURL: dir.appendingPathComponent("overrides.json"))
        let service = LyricsService(cache: cache, overrideStore: store)
        let state = makeState()

        let signature = LyricsMatcher.signature(
            title: state.title, artist: state.artist, durationMs: state.durationMs
        )
        cache.store(.synced("[00:01.00]Cached"), signature: signature)
        service.setOverride(.synced("[00:01.00]Manual"), providerName: "QQ Music", for: state)

        let outcome = await service.fetchOutcome(for: state, overrideOrder: [.lrclib])
        #expect(outcome.result == .synced("[00:01.00]Manual"))
        #expect(outcome.isManualOverride)
        #expect(outcome.sourceDescription == "QQ Music")
        #expect(outcome.attemptedProviders.isEmpty)

        service.clearOverride(for: state)
        let after = await service.fetchOutcome(for: state, overrideOrder: [.lrclib])
        #expect(after.result == .synced("[00:01.00]Cached"))
        #expect(!after.isManualOverride)

        try? FileManager.default.removeItem(at: dir)
    }

    @Test func candidatePreviewShowsFirstLines() {
        let candidate = LyricsCandidate(
            provider: .qqMusic,
            result: .synced("[00:01.00]Line one\n[00:05.00]Line two\n[00:09.00]Line three")
        )
        #expect(candidate.preview == "Line one / Line two")
        #expect(candidate.id == "qqmusic")
    }
}
