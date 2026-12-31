import Foundation

/// AMLL TTML DB — community word-timed lyrics keyed by Spotify track ID.
/// Only fires when the track carries a Spotify id (the lookup is by platform id).
struct AmllLyricsClient {
    private let session: URLSession
    private let baseURL = URL(string: "https://amll-ttml-db.stevexmh.net")!

    init(session: URLSession = .shared) {
        self.session = session
    }

    func fetchLyrics(spotifyTrackID: String?) async throws -> LyricsFetchResult {
        guard let id = spotifyTrackID?.trimmingCharacters(in: .whitespacesAndNewlines), !id.isEmpty else {
            return .notFound
        }
        var components = URLComponents(
            url: baseURL.appendingPathComponent("spotify/\(id)"), resolvingAgainstBaseURL: false
        )!
        components.queryItems = [URLQueryItem(name: "format", value: "lrc")]
        guard let url = components.url else { return .notFound }
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw LyricsProviderError.invalidResponse }
        switch http.statusCode {
        case 200: break
        case 404: return .notFound
        default: throw LyricsProviderError.httpStatus(http.statusCode)
        }
        guard let text = String(data: data, encoding: .utf8), text.contains("[") else { return .notFound }
        guard !LRCParser.parse(text).isEmpty else { return .notFound }
        return .synced(text)
    }
}
