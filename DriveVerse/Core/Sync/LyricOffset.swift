import Foundation

/// Global lyric timing offset: a fixed nudge applied to the position used for
/// lyric line lookup. Positive values make lyrics appear earlier (the lookup
/// position is `playback + offset`), matching Lyricue's convention.
enum LyricOffset {
    static let storageKey = "lyricOffsetMs"
    static let minMs = -3000
    static let maxMs = 3000
    static let stepMs = 50

    /// Rounds to the nearest step and clamps to the allowed range.
    static func normalize(_ ms: Int) -> Int {
        let stepped = Int((Double(ms) / Double(stepMs)).rounded()) * stepMs
        return min(maxMs, max(minMs, stepped))
    }

    /// The offset persisted in UserDefaults, normalized.
    static var stored: Int {
        normalize(UserDefaults.standard.integer(forKey: storageKey))
    }
}
