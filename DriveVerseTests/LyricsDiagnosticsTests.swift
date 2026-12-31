import Foundation
import Testing
@testable import DriveVerse

@Suite(.serialized) struct LyricsDiagnosticsTests {
    @Test func storeRecordsCapsAndClears() {
        let store = LyricsDiagnosticsStore(limit: 3)
        for i in 0..<5 {
            store.record(LyricsProviderAttempt(
                provider: .lrclib, title: "T\(i)", artist: "A", outcome: .notFound, durationMs: i
            ))
        }
        let items = store.snapshot()
        #expect(items.count == 3)
        #expect(items.first?.title == "T2")
        #expect(items.last?.title == "T4")
        store.clear()
        #expect(store.snapshot().isEmpty)
    }

    @Test func localProviderMissIsRecordedAsNotFound() async {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("driveverse-diag-local-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let diagnostics = LyricsDiagnosticsStore()
        let service = LyricsService(
            localClient: LocalLRCClient(directory: dir),
            cache: LyricsCache(directory: dir.appendingPathComponent("cache")),
            overrideStore: LyricsOverrideStore(fileURL: dir.appendingPathComponent("overrides.json")),
            diagnostics: diagnostics
        )
        let state = NowPlayingState(
            title: "NoSuchSong", artist: "Nobody", album: nil, durationMs: 100_000,
            positionMs: 0, isPlaying: true, source: .appleMusic, capturedAt: Date()
        )
        let outcome = await service.fetchOutcome(for: state, overrideOrder: [.local])
        #expect(outcome.result == .notFound)

        let attempts = diagnostics.snapshot()
        #expect(!attempts.isEmpty)
        #expect(attempts.allSatisfy { $0.provider == .local && $0.outcome == .notFound })

        try? FileManager.default.removeItem(at: dir)
    }
}
