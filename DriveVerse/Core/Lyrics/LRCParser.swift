import Foundation

struct LRCLine: Equatable, Hashable {
    let timeMs: Int
    let text: String
    /// Aligned translation line, when the lyrics source returned one.
    let translation: String?
    /// Aligned romanization line (pinyin / romaji), when available.
    let romanization: String?

    init(timeMs: Int, text: String, translation: String? = nil, romanization: String? = nil) {
        self.timeMs = timeMs
        self.text = text
        self.translation = translation
        self.romanization = romanization
    }
}

/// Pure LRC parser. No I/O, no state — heavily unit-tested.
enum LRCParser {
    /// A translation timestamp must be within this many milliseconds of the
    /// main line's timestamp to be attached to it.
    static let translationToleranceMs = 120

    /// Parses LRC text into time-sorted, non-empty lyric lines.
    ///
    /// Supports multiple timestamp tags per line (`[00:10.00][00:45.00]Chorus`),
    /// `[mm:ss]`, `[mm:ss.x]`–`[mm:ss.xxx]`, and `[mm:ss:xx]` timestamps, and the
    /// `[offset:±ms]` tag (positive offset shifts lyrics earlier, per LRC
    /// convention). Metadata tags (`[ar:]`, `[ti:]`, `[al:]`, …) are ignored.
    ///
    /// When `translationRaw` / `romanizationRaw` are provided (the provider's
    /// aligned tracks), each line gets the nearest entry within ±120 ms.
    static func parse(
        _ raw: String, translationRaw: String? = nil, romanizationRaw: String? = nil
    ) -> [LRCLine] {
        let lines = parseTimed(raw)
        let translations = parseTimed(translationRaw ?? "", useOffsetTag: false)
        let romanizations = parseTimed(romanizationRaw ?? "", useOffsetTag: false)
        guard !translations.isEmpty || !romanizations.isEmpty else { return lines }

        return lines.map { line in
            LRCLine(
                timeMs: line.timeMs,
                text: line.text,
                translation: nearestText(in: translations, to: line),
                romanization: nearestText(in: romanizations, to: line)
            )
        }
    }

    private static func nearestText(in track: [LRCLine], to line: LRCLine) -> String? {
        guard !track.isEmpty else { return nil }
        let nearest = track.min { abs($0.timeMs - line.timeMs) < abs($1.timeMs - line.timeMs) }
        return nearest.flatMap { candidate -> String? in
            guard abs(candidate.timeMs - line.timeMs) <= translationToleranceMs,
                  candidate.text != line.text else { return nil }
            return candidate.text
        }
    }

    /// Parses timestamped text into time-sorted lines. `useOffsetTag` controls
    /// whether a `[offset:]` tag in this document shifts its timestamps (the
    /// translation track is merged by raw timestamp, so it must not).
    private static func parseTimed(_ raw: String, useOffsetTag: Bool = true) -> [LRCLine] {
        var offsetMs = 0
        var entries: [(timeMs: Int, text: String)] = []

        for rawLine in raw.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("[") else { continue }

            var times: [Int] = []
            var rest = Substring(line)
            while rest.first == "[", let close = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex)..<close]
                rest = rest[rest.index(after: close)...]
                if let ms = timestampMs(tag) {
                    times.append(ms)
                } else if useOffsetTag, let offset = offsetValue(tag) {
                    offsetMs = offset
                }
                // else: metadata tag — ignore
            }

            let text = rest.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { continue }
            for time in times {
                entries.append((time, text))
            }
        }

        return entries
            .map { LRCLine(timeMs: max(0, $0.timeMs - offsetMs), text: $0.text) }
            .sorted { $0.timeMs < $1.timeMs }
    }

    /// `mm:ss`, `mm:ss.frac` (1–3 digits), or `mm:ss:frac`. Returns nil for
    /// anything else, which is how metadata tags are filtered out.
    private static func timestampMs(_ tag: Substring) -> Int? {
        let comps = tag.split(separator: ":")
        guard comps.count == 2 || comps.count == 3, let minutes = Int(comps[0]) else { return nil }

        var secondsPart = comps[1]
        var fracPart: Substring? = comps.count == 3 ? comps[2] : nil
        if fracPart == nil, let dot = secondsPart.firstIndex(of: ".") {
            fracPart = secondsPart[secondsPart.index(after: dot)...]
            secondsPart = secondsPart[..<dot]
        }
        guard let seconds = Int(secondsPart), minutes >= 0, (0..<60).contains(seconds) else { return nil }

        var fracMs = 0
        if let frac = fracPart, !frac.isEmpty {
            let digits = frac.prefix(3)
            guard let value = Int(digits) else { return nil }
            switch digits.count {
            case 1: fracMs = value * 100
            case 2: fracMs = value * 10
            default: fracMs = value
            }
        }
        return (minutes * 60 + seconds) * 1000 + fracMs
    }

    private static func offsetValue(_ tag: Substring) -> Int? {
        let lower = tag.lowercased()
        guard lower.hasPrefix("offset:") else { return nil }
        return Int(lower.dropFirst("offset:".count).trimmingCharacters(in: .whitespaces))
    }
}
