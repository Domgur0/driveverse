import Foundation
import CoreVideo
import CoreMedia
import Testing
@testable import DriveVerse

#if os(iOS)
@Suite struct PiPLyricsContentTests {
    private func makeState(title: String = "Song", artist: String = "Artist") -> NowPlayingState {
        NowPlayingState(
            title: title, artist: artist, album: nil, durationMs: 200_000,
            positionMs: 0, isPlaying: true, source: .spotify, capturedAt: Date()
        )
    }

    private func makePosition(
        line: String = "Hello",
        next: String? = "World",
        translation: String? = "你好"
    ) -> LyricsPosition {
        LyricsPosition(
            positionMs: 1000, lineIndex: 0, currentLine: line, nextLine: next,
            currentTranslation: translation, nextTranslation: nil,
            currentRomanization: nil, nextRomanization: nil,
            lineProgress: 0, trackProgress: 0, isPlaying: true
        )
    }

    @Test func translationIsPreferredAsSecondaryLine() {
        let content = PiPLyricsContent.make(state: makeState(), position: makePosition(), showTranslation: true)
        #expect(content.currentLine == "Hello")
        #expect(content.secondaryLine == "你好")
    }

    @Test func nextLineIsUsedWhenTranslationIsOff() {
        let content = PiPLyricsContent.make(state: makeState(), position: makePosition(), showTranslation: false)
        #expect(content.secondaryLine == "World")
    }

    @Test func nextLineIsUsedWhenNoTranslation() {
        let content = PiPLyricsContent.make(
            state: makeState(), position: makePosition(translation: nil), showTranslation: true
        )
        #expect(content.secondaryLine == "World")
    }

    @Test func placeholderWithoutPlayback() {
        let content = PiPLyricsContent.make(state: nil, position: nil, showTranslation: true)
        #expect(content.currentLine.contains("♪"))
        #expect(content.secondaryLine == nil)
        #expect(!content.isPlaying)
    }

    @Test func titleUsedBeforeFirstLine() {
        let position = LyricsPosition(
            positionMs: 0, lineIndex: nil, currentLine: nil, nextLine: "Hello",
            currentTranslation: nil, nextTranslation: nil,
            currentRomanization: nil, nextRomanization: nil,
            lineProgress: 0, trackProgress: 0, isPlaying: true
        )
        let content = PiPLyricsContent.make(
            state: makeState(title: "My Song"), position: position, showTranslation: true
        )
        #expect(content.currentLine == "♪ My Song")
        #expect(content.secondaryLine == "Hello")
    }

    @Test func singleLineDropsSecondaryLine() {
        let content = PiPLyricsContent.make(
            state: makeState(), position: makePosition(), showTranslation: true, singleLine: true
        )
        #expect(content.singleLine)
        #expect(content.currentLine == "Hello")
        #expect(content.secondaryLine == nil)
    }

    @Test func rendererProducesExpectedPixelBuffer() {
        let content = PiPLyricsContent.make(state: makeState(), position: makePosition(), showTranslation: true)
        let buffer = PiPLyricsRenderer.render(content)
        #expect(buffer != nil)
        if let buffer {
            #expect(CVPixelBufferGetWidth(buffer) == 960)
            #expect(CVPixelBufferGetHeight(buffer) == 192)
            #expect(PiPLyricsRenderer.sampleBuffer(
                from: buffer,
                presentationTime: CMTime(value: 1, timescale: 600)
            ) != nil)
        }
    }

    @Test func rendererHandlesSingleLine() {
        let content = PiPLyricsContent.make(
            state: makeState(), position: makePosition(), showTranslation: true, singleLine: true
        )
        let buffer = PiPLyricsRenderer.render(content)
        #expect(buffer != nil)
        if let buffer {
            #expect(CVPixelBufferGetWidth(buffer) == 960)
            #expect(CVPixelBufferGetHeight(buffer) == 192)
        }
    }
}
#endif
