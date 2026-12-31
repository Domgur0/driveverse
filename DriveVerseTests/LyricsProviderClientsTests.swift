import Foundation
import Testing
@testable import DriveVerse

extension HTTPStubbedTests {
    @Suite(.serialized) struct LyricsProviderClientsTests {
        @Test func musixmatchTokenSearchSubtitleFlow() async throws {
            StubURLProtocol.reset { request in
                let url = request.url!
                if url.path.contains("token.get") {
                    return (200, Data(#"{"message":{"body":{"user_token":"tok123"}}}"#.utf8))
                }
                if url.path.contains("macro.search") {
                    return (200, Data(#"{"message":{"body":{"track_list":[{"track":{"track_id":42,"track_name":"My Song"}}]}}}"#.utf8))
                }
                if url.path.contains("track.subtitle.get") {
                    return (200, Data(#"{"message":{"body":{"subtitle":{"subtitle_body":"[00:01.00]Hello"}}}}"#.utf8))
                }
                return (404, Data())
            }
            let client = MusixmatchLyricsClient(session: StubURLProtocol.makeSession())
            let result = try await client.fetchLyrics(title: "My Song", artist: "Artist")
            #expect(result == .synced("[00:01.00]Hello"))
            #expect(StubURLProtocol.requests.count == 3)
        }

        @Test func amllUsesSpotifyTrackID() async throws {
            StubURLProtocol.reset { _ in
                (200, Data("[00:01.00]Hello\n[00:05.00]World".utf8))
            }
            let client = AmllLyricsClient(session: StubURLProtocol.makeSession())
            let result = try await client.fetchLyrics(spotifyTrackID: "abc123")
            #expect(result == .synced("[00:01.00]Hello\n[00:05.00]World"))
            let url = StubURLProtocol.requests.first?.url?.absoluteString ?? ""
            #expect(url.contains("/spotify/abc123"))
            #expect(url.contains("format=lrc"))
        }

        @Test func amllWithoutSpotifyIDIsNotFound() async throws {
            StubURLProtocol.reset { _ in (200, Data()) }
            let client = AmllLyricsClient(session: StubURLProtocol.makeSession())
            let result = try await client.fetchLyrics(spotifyTrackID: nil)
            #expect(result == .notFound)
            #expect(StubURLProtocol.requests.isEmpty)
        }

        @Test func spicyWithoutKeyThrowsMissingCredential() async {
            let client = SpicyLyricsClient(keyProvider: { nil })
            await #expect(throws: LyricsProviderError.missingCredential("Spicy Lyrics key")) {
                _ = try await client.fetchLyrics(title: "Song", artist: "Artist")
            }
        }

        @Test func spicyConvertsTimedContentWithTranslation() {
            let json = """
            {"Body":{"Content":[
              {"Type":"Vocal","StartTime":1.0,"Text":"Hello","TranslatedText":"你好"},
              {"Type":"Interlude","StartTime":2.0,"Text":"..."},
              {"Type":"Vocal","StartTime":3.5,"Lead":{"Syllables":[{"Text":"Wor"},{"Text":"ld"}]}}
            ]}}
            """
            let result = SpicyLyricsClient.convert(data: Data(json.utf8))
            guard case .synced(let doc) = result else {
                Issue.record("expected synced lyrics")
                return
            }
            #expect(doc.lrc.contains("[00:01.00]Hello"))
            #expect(doc.lrc.contains("[00:03.50]World"))
            #expect(!doc.lrc.contains("Interlude"))
            #expect(doc.translation?.contains("[00:01.00]你好") == true)
        }

        @Test func spicyConvertsStaticLinesToPlain() {
            let json = #"{"Body":{"Lines":[{"Text":"Line one"},{"Text":"Line two"}]}}"#
            let result = SpicyLyricsClient.convert(data: Data(json.utf8))
            #expect(result == .plain("Line one\nLine two"))
        }
    }
}
