import Testing
@testable import DriveVerse

@Suite struct TransliteratorTests {
    @Test func englishPassesThroughUntouched() {
        #expect(Transliterator.latinized("Hello, world! (feat. Someone)") == "Hello, world! (feat. Someone)")
        // Latin-script diacritics are the artist's choice — keep them.
        #expect(Transliterator.latinized("café Motörhead") == "café Motörhead")
    }

    @Test func devanagariBecomesLatin() {
        let out = Transliterator.latinized("तुम ही हो")
        #expect(!Transliterator.needsLatinization(out))
        #expect(out.lowercased().contains("tum"))
        #expect(out.lowercased().contains("ho"))
    }

    @Test func cyrillicBecomesLatin() {
        let out = Transliterator.latinized("Привет")
        #expect(!Transliterator.needsLatinization(out))
        #expect(out.lowercased().hasPrefix("privet"))
    }

    @Test func mixedLineKeepsLatinPartsAndConvertsTheRest() {
        let out = Transliterator.latinized("Baby मेरी jaan")
        #expect(out.contains("Baby"))
        #expect(out.contains("jaan"))
        #expect(!Transliterator.needsLatinization(out))
    }

    @Test func emptyAndSymbolLinesUnchanged() {
        #expect(Transliterator.latinized("") == "")
        #expect(Transliterator.latinized("♪") == "♪")
    }

    @Test func chineseLyricsKeepHanCharacters() {
        #expect(Transliterator.latinized("我爱你中国") == "我爱你中国")
        #expect(Transliterator.latinized("月亮代表我的心") == "月亮代表我的心")
        #expect(!Transliterator.needsLatinization("我爱你中国"))
    }

    @Test func mixedChineseAndLatinStaysIntact() {
        #expect(Transliterator.latinized("Baby 我爱你") == "Baby 我爱你")
    }

    @Test func japaneseKanaTriggersWholeDocumentPreservation() {
        // AppModel keeps an entire Japanese lyrics document untouched when
        // `containsJapaneseKana` is true, so mixed kanji+kana lines stay
        // Japanese. A kana-only line passed directly to `latinized` converts
        // to romaji, and its mixed script is detected here.
        #expect(Transliterator.containsJapaneseKana("君のことが好き"))
        let out = Transliterator.latinized("ありがとう")
        #expect(out != "ありがとう")
        #expect(!Transliterator.containsNonLatin(out))
    }

    @Test func japaneseKanaDetection() {
        #expect(Transliterator.containsJapaneseKana("君のことが好き"))
        #expect(Transliterator.containsJapaneseKana("ありがとう"))
        #expect(!Transliterator.containsJapaneseKana("我爱你中国"))
        #expect(!Transliterator.containsJapaneseKana("Hello, world!"))
    }
}

@Suite struct TransliteratorRomanizationTests {
    @Test func romanizedConvertsHanToPinyin() {
        let out = Transliterator.romanized("我爱你")
        #expect(out.lowercased().contains("wo"))
        #expect(!Transliterator.containsNonLatin(out))
    }

    @Test func romanizedLeavesLatinUntouched() {
        #expect(Transliterator.romanized("Hello, world!") == "Hello, world!")
    }

    @Test func containsNonLatinIncludesHan() {
        #expect(Transliterator.containsNonLatin("你好"))
        #expect(!Transliterator.containsNonLatin("Hello"))
    }
}
