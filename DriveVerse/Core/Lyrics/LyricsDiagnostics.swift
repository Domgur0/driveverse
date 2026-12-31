import Foundation

/// One provider attempt, recorded for the diagnostics page.
struct LyricsProviderAttempt: Identifiable, Equatable {
    enum Outcome: String {
        case found
        case notFound
        case failed
    }

    let id: UUID
    let provider: LyricsProvider
    let title: String
    let artist: String
    let outcome: Outcome
    /// Error description for `.failed` attempts (e.g. "HTTP 500").
    let detail: String?
    let durationMs: Int
    let date: Date

    init(
        id: UUID = UUID(),
        provider: LyricsProvider,
        title: String,
        artist: String,
        outcome: Outcome,
        detail: String? = nil,
        durationMs: Int,
        date: Date = Date()
    ) {
        self.id = id
        self.provider = provider
        self.title = title
        self.artist = artist
        self.outcome = outcome
        self.detail = detail
        self.durationMs = durationMs
        self.date = date
    }
}

/// Thread-safe ring buffer of recent provider attempts. In-memory only — it is
/// a troubleshooting aid, so nothing is persisted or uploaded.
final class LyricsDiagnosticsStore {
    static let shared = LyricsDiagnosticsStore()

    private let lock = NSLock()
    private var items: [LyricsProviderAttempt] = []
    private let limit: Int

    init(limit: Int = 100) {
        self.limit = limit
    }

    func record(_ attempt: LyricsProviderAttempt) {
        lock.lock()
        defer { lock.unlock() }
        items.append(attempt)
        if items.count > limit {
            items.removeFirst(items.count - limit)
        }
    }

    func snapshot() -> [LyricsProviderAttempt] {
        lock.lock()
        defer { lock.unlock() }
        return items
    }

    func clear() {
        lock.lock()
        defer { lock.unlock() }
        items.removeAll()
    }
}
