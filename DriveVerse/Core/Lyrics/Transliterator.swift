import Foundation

/// Romanizes lyric text so most languages display in Latin ("English")
/// letters — Devanagari (Hindi), Gurmukhi, Cyrillic, kana, Hangul, etc. —
/// using the ICU transforms built into Foundation: fully offline, no
/// dependencies. Pure-Latin text passes through untouched so English lyrics
/// (and accents the artist chose, like "Motörhead") are never mangled.
///
/// Han characters (Chinese, and Japanese kanji) are deliberately kept as-is:
/// Chinese lyrics should read as Chinese, not pinyin. Any line containing
/// Han is passed through whole, so Japanese lines with kanji stay Japanese.
enum Transliterator {
    /// Japanese lyrics should remain in their original writing system. Check
    /// the complete lyrics (rather than each line) so kanji-only lines in a
    /// Japanese song are preserved too — a pure-kana line has no Han, so it
    /// would otherwise be romanized to rōmaji.
    static func containsJapaneseKana(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            (0x3040...0x30FF).contains(scalar.value) || // Hiragana + Katakana
            (0x31F0...0x31FF).contains(scalar.value) || // Katakana extensions
            (0xFF66...0xFF9F).contains(scalar.value)    // Half-width Katakana
        }
    }

    static func latinized(_ text: String) -> String {
        guard needsLatinization(text) else { return text }
        let latin = text.applyingTransform(.toLatin, reverse: false) ?? text
        return latin.applyingTransform(.stripDiacritics, reverse: false) ?? latin
    }

    /// True when the text contains any non-Latin script, Han included.
    static func containsNonLatin(_ text: String) -> Bool {
        text.range(of: "[^\\p{Latin}\\p{Common}\\p{Inherited}]", options: .regularExpression) != nil
    }

    /// Romanization for display as a secondary line: like `latinized`, but Han
    /// is converted too (pinyin for Chinese, romaji for Japanese). Pure-Latin
    /// text passes through unchanged.
    static func romanized(_ text: String) -> String {
        guard containsNonLatin(text) else { return text }
        let latin = text.applyingTransform(.toLatin, reverse: false) ?? text
        return latin.applyingTransform(.stripDiacritics, reverse: false) ?? latin
    }

    /// True when the text contains characters from a non-Latin script other
    /// than Han (which is kept as written).
    static func needsLatinization(_ text: String) -> Bool {
        text.range(of: "[^\\p{Latin}\\p{Common}\\p{Inherited}\\p{Han}]", options: .regularExpression) != nil
    }
}
