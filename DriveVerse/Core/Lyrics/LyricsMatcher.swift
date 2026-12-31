import Foundation

/// Title/artist normalization for querying LRCLIB and for cache keys.
enum LyricsMatcher {
    /// "Song (feat. X) - Remix" → "song"
    static func normalizeTitle(_ raw: String) -> String {
        var s = raw.lowercased()
        s = stripBracketed(s)
        if let dash = s.range(of: " - ") {
            s = String(s[..<dash.lowerBound])
        }
        s = stripFeatClause(s)
        return collapseWhitespace(s)
    }

    /// "Rihanna feat. JAY-Z" → "rihanna"
    static func normalizeArtist(_ raw: String) -> String {
        var s = raw.lowercased()
        s = stripBracketed(s)
        s = stripFeatClause(s)
        return collapseWhitespace(s)
    }

    /// Cache key for a track. Duration is bucketed to 5 s so slightly different
    /// reports of the same track (Apple Music vs Spotify) usually collide.
    static func signature(title: String, artist: String, durationMs: Int?) -> String {
        let bucket = durationMs.map { Int((Double($0) / 5000.0).rounded()) } ?? -1
        return "\(normalizeTitle(title))|\(normalizeArtist(artist))|\(bucket)"
    }

    /// Picks the `/api/search` result whose normalized title matches and whose
    /// duration is within ±3 s (when we know ours); prefers synced lyrics.
    static func bestMatch(from candidates: [LRCLIBResponse], title: String, durationMs: Int?) -> LRCLIBResponse? {
        let wantedTitle = normalizeTitle(title)
        let matches = candidates.filter { candidate in
            guard normalizeTitle(candidate.trackName ?? "") == wantedTitle else { return false }
            guard let durationMs else { return true }
            guard let duration = candidate.duration else { return false }
            return abs(duration * 1000 - Double(durationMs)) <= 3000
        }
        return matches.first { $0.syncedLyrics?.isEmpty == false } ?? matches.first
    }

    /// Cleans title for fuzzy fallback searches while preserving original casing.
    /// E.g. "Song (Live)" → "Song", "Track - Anime Size -" → "Track", "Title feat. Guest" → "Title"
    static func cleanTitleForSearch(_ raw: String) -> String {
        var s = stripBracketed(raw)
        if let dash = s.range(of: " - ") {
            s = String(s[..<dash.lowerBound])
        }
        s = stripFeatClauseCaseInsensitive(s)
        let cleaned = collapseWhitespace(s)
        return cleaned.isEmpty ? raw : cleaned
    }

    /// Cleans artist for fuzzy fallback searches while preserving original casing.
    /// E.g. "Artist feat. Singer" → "Artist"
    static func cleanArtistForSearch(_ raw: String) -> String {
        var s = stripBracketed(raw)
        s = stripFeatClauseCaseInsensitive(s)
        let cleaned = collapseWhitespace(s)
        return cleaned.isEmpty ? raw : cleaned
    }

    // MARK: - Traditional / Simplified variants

    /// Traditional → Simplified via the ICU transform built into Foundation.
    /// Returns the input unchanged when nothing changes or the transform fails.
    static func simplified(_ text: String) -> String {
        let transform = StringTransform("Traditional-Simplified")
        return text.applyingTransform(transform, reverse: false) ?? text
    }

    /// Query variants that improve hit rates when the catalogue is indexed in
    /// Simplified Chinese but the player reports Traditional titles/artists.
    /// Same-script first, then title only, then artist only, then both.
    static func searchVariants(title: String, artist: String) -> [(title: String, artist: String)] {
        let simpTitle = simplified(title)
        let simpArtist = simplified(artist)
        var out: [(title: String, artist: String)] = []
        func add(_ t: String, _ a: String) {
            if !out.contains(where: { $0.title == t && $0.artist == a }) {
                out.append((t, a))
            }
        }
        add(title, artist)
        add(simpTitle, artist)
        add(title, simpArtist)
        add(simpTitle, simpArtist)
        return out
    }

    // MARK: - Helpers

    private static func stripFeatClauseCaseInsensitive(_ s: String) -> String {
        var s = s
        let lower = s.lowercased()
        for marker in featMarkers {
            if let r = lower.range(of: marker) {
                s = String(s[..<r.lowerBound])
            }
        }
        return s
    }

    /// Removes every `(…)` and `[…]` segment.
    private static func stripBracketed(_ s: String) -> String {
        var out = ""
        var depth = 0
        for ch in s {
            if ch == "(" || ch == "[" {
                depth += 1
            } else if ch == ")" || ch == "]" {
                if depth > 0 { depth -= 1 }
            } else if depth == 0 {
                out.append(ch)
            }
        }
        return out
    }

    private static let featMarkers = [" feat. ", " feat ", " featuring ", " ft. ", " ft "]

    private static func stripFeatClause(_ s: String) -> String {
        var s = s
        for marker in featMarkers {
            if let r = s.range(of: marker) {
                s = String(s[..<r.lowerBound])
            }
        }
        return s
    }

    private static func collapseWhitespace(_ s: String) -> String {
        s.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }
}
