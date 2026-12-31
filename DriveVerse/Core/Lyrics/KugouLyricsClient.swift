import Foundation

/// Direct client for Kugou Music's public lyrics API (http://lyrics.kugou.com).
/// No API key or token required. Extensive database covering J-POP, anime, vocaloid,
/// idol songs, and western tracks with timestamped LRC format.
struct KugouLyricsClient {
    private struct SearchResponse: Decodable {
        let status: Int
        let candidates: [Candidate]?
    }

    private struct Candidate: Decodable {
        let id: String
        let accesskey: String
        let singer: String?
        let song: String?
        let duration: Int?
    }

    private struct DownloadResponse: Decodable {
        let status: Int
        let content: String?
        let fmt: String?
    }

    private let session: URLSession
    private let searchURL = URL(string: "https://lyrics.kugou.com/search")!
    private let downloadURL = URL(string: "https://lyrics.kugou.com/download")!

    init(session: URLSession = .shared) {
        self.session = session
    }

    func fetchLyrics(title: String, artist: String, durationMs: Int?) async throws -> LyricsFetchResult {
        let query = "\(title) \(artist)".trimmingCharacters(in: .whitespacesAndNewlines)
        guard let candidate = try await searchCandidate(query: query, title: title, artist: artist, durationMs: durationMs) else {
            // Also try title-only search if "Title Artist" yields nothing
            if let titleCandidate = try await searchCandidate(query: title, title: title, artist: artist, durationMs: durationMs) {
                return try await downloadLyrics(id: titleCandidate.id, accessKey: titleCandidate.accesskey)
            }
            return .notFound
        }

        return try await downloadLyrics(id: candidate.id, accessKey: candidate.accesskey)
    }

    private func searchCandidate(query: String, title: String, artist: String, durationMs: Int?) async throws -> Candidate? {
        var components = URLComponents(url: searchURL, resolvingAgainstBaseURL: false)!
        var queryItems = [
            URLQueryItem(name: "ver", value: "1"),
            URLQueryItem(name: "man", value: "yes"),
            URLQueryItem(name: "client", value: "pc"),
            URLQueryItem(name: "keyword", value: query),
        ]
        if let durationMs, durationMs > 0 {
            queryItems.append(URLQueryItem(name: "duration", value: String(durationMs)))
        }
        components.queryItems = queryItems
        guard let url = components.url else { return nil }

        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw LyricsProviderError.invalidResponse }
        guard http.statusCode == 200 else { throw LyricsProviderError.httpStatus(http.statusCode) }
        guard let searchRes = try? JSONDecoder().decode(SearchResponse.self, from: data),
              searchRes.status == 200,
              let candidates = searchRes.candidates, !candidates.isEmpty else {
            return nil
        }

        // Pick best matching candidate (duration within ±10s or matching title)
        let normTitle = LyricsMatcher.normalizeTitle(title)
        if let best = candidates.first(where: { candidate in
            guard let candSong = candidate.song else { return false }
            let match = LyricsMatcher.normalizeTitle(candSong) == normTitle
            if let durationMs, let candDuration = candidate.duration {
                return match && abs(candDuration - durationMs) <= 10_000
            }
            return match
        }) {
            return best
        }

        // Fallback to top candidate if present
        return candidates.first
    }

    private func downloadLyrics(id: String, accessKey: String) async throws -> LyricsFetchResult {
        var components = URLComponents(url: downloadURL, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "ver", value: "1"),
            URLQueryItem(name: "client", value: "pc"),
            URLQueryItem(name: "id", value: id),
            URLQueryItem(name: "accesskey", value: accessKey),
            URLQueryItem(name: "fmt", value: "lrc"),
            URLQueryItem(name: "charset", value: "utf8"),
        ]
        guard let url = components.url else { return .notFound }

        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw LyricsProviderError.invalidResponse }
        guard http.statusCode == 200 else { throw LyricsProviderError.httpStatus(http.statusCode) }
        guard let downloadRes = try? JSONDecoder().decode(DownloadResponse.self, from: data),
              downloadRes.status == 200,
              let b64 = downloadRes.content,
              let decodedData = Data(base64Encoded: b64),
              let lrcText = String(data: decodedData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !lrcText.isEmpty else {
            return .notFound
        }

        return .synced(lrcText)
    }
}
