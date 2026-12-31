import Testing
@testable import DriveVerse

@Suite struct LRCParserTests {
    @Test func basicLine() {
        let lines = LRCParser.parse("[00:12.34]Hello world")
        #expect(lines == [LRCLine(timeMs: 12_340, text: "Hello world")])
    }

    @Test func multipleTagsPerLine() {
        let lines = LRCParser.parse("""
        [00:10.00][00:45.00]Chorus line
        [00:20.00]Verse line
        """)
        #expect(lines == [
            LRCLine(timeMs: 10_000, text: "Chorus line"),
            LRCLine(timeMs: 20_000, text: "Verse line"),
            LRCLine(timeMs: 45_000, text: "Chorus line"),
        ])
    }

    @Test func positiveOffsetShiftsEarlier() {
        let lines = LRCParser.parse("""
        [offset:+1000]
        [00:10.00]Line
        """)
        #expect(lines == [LRCLine(timeMs: 9_000, text: "Line")])
    }

    @Test func negativeOffsetShiftsLater() {
        let lines = LRCParser.parse("""
        [offset:-500]
        [00:10.00]Line
        """)
        #expect(lines == [LRCLine(timeMs: 10_500, text: "Line")])
    }

    @Test func offsetClampsAtZero() {
        let lines = LRCParser.parse("""
        [offset:+5000]
        [00:03.00]Early line
        """)
        #expect(lines == [LRCLine(timeMs: 0, text: "Early line")])
    }

    @Test func outOfOrderTimestampsAreSorted() {
        let lines = LRCParser.parse("""
        [00:30.00]Third
        [00:10.00]First
        [00:20.00]Second
        """)
        #expect(lines.map(\.text) == ["First", "Second", "Third"])
        #expect(lines.map(\.timeMs) == [10_000, 20_000, 30_000])
    }

    @Test func metadataTagsIgnored() {
        let lines = LRCParser.parse("""
        [ar:Queen]
        [ti:Bohemian Rhapsody]
        [al:A Night at the Opera]
        [length:05:55]
        [by:someone]
        [00:01.00]Is this the real life
        """)
        #expect(lines == [LRCLine(timeMs: 1_000, text: "Is this the real life")])
    }

    @Test func emptyTextLinesStripped() {
        let lines = LRCParser.parse("""
        [00:05.00]
        [00:06.00]
        [00:07.00]Real text
        """)
        #expect(lines == [LRCLine(timeMs: 7_000, text: "Real text")])
    }

    @Test func fractionalDigitVariants() {
        #expect(LRCParser.parse("[01:02.5]X") == [LRCLine(timeMs: 62_500, text: "X")])
        #expect(LRCParser.parse("[01:02.50]X") == [LRCLine(timeMs: 62_500, text: "X")])
        #expect(LRCParser.parse("[01:02.500]X") == [LRCLine(timeMs: 62_500, text: "X")])
        #expect(LRCParser.parse("[01:02]X") == [LRCLine(timeMs: 62_000, text: "X")])
    }

    @Test func colonFractionSeparator() {
        #expect(LRCParser.parse("[00:10:50]X") == [LRCLine(timeMs: 10_500, text: "X")])
    }

    @Test func nonTaggedLinesIgnored() {
        let lines = LRCParser.parse("""
        Just some stray text
        [00:10.00]Actual lyric
        """)
        #expect(lines == [LRCLine(timeMs: 10_000, text: "Actual lyric")])
    }

    @Test func emptyInput() {
        #expect(LRCParser.parse("") == [])
        #expect(LRCParser.parse("[ar:Nobody]") == [])
    }
}

@Suite struct LRCParserTranslationTests {
    @Test func translationMergedByNearestTimestamp() {
        let main = """
        [00:01.00]Hello
        [00:05.00]World
        """
        let translation = """
        [00:01.05]你好
        [00:05.00]世界
        """
        let lines = LRCParser.parse(main, translationRaw: translation)
        #expect(lines[0].translation == "你好")
        #expect(lines[1].translation == "世界")
    }

    @Test func translationBeyondToleranceIsDropped() {
        let lines = LRCParser.parse("[00:10.00]Hello", translationRaw: "[00:10.50]你好")
        #expect(lines[0].translation == nil)
    }

    @Test func translationEqualOrEmptyIsDropped() {
        let lines = LRCParser.parse("[00:10.00]Hello", translationRaw: "[00:10.00]Hello\n[00:10.00]")
        #expect(lines[0].translation == nil)
    }

    @Test func translationIgnoresOffsetTag() {
        let lines = LRCParser.parse("[offset:100]\n[00:10.00]Hello", translationRaw: "[offset:100]\n[00:10.00]你好")
        #expect(lines[0].timeMs == 9_900)
        #expect(lines[0].translation == "你好")
    }
}

@Suite struct LRCParserRomanizationTests {
    @Test func romanizationMergedByNearestTimestamp() {
        let main = """
        [00:01.00]你好
        [00:05.00]世界
        """
        let romanization = """
        [00:01.00]ni hao
        [00:05.00]shi jie
        """
        let lines = LRCParser.parse(main, romanizationRaw: romanization)
        #expect(lines[0].romanization == "ni hao")
        #expect(lines[1].romanization == "shi jie")
    }

    @Test func translationAndRomanizationCoexist() {
        let lines = LRCParser.parse(
            "[00:10.00]你好",
            translationRaw: "[00:10.00]Hello",
            romanizationRaw: "[00:10.00]ni hao"
        )
        #expect(lines[0].translation == "Hello")
        #expect(lines[0].romanization == "ni hao")
    }
}
