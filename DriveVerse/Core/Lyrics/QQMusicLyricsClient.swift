import Foundation

/// Fetches synchronized and plain lyrics from QQ Music (Tencent Music).
/// Free, zero authentication required, highly reliable for J-POP, anime, and idol music.
struct QQMusicLyricsClient {
    private struct SearchResponse: Decodable {
        struct DataClass: Decodable {
            struct SongClass: Decodable {
                struct SongItem: Decodable {
                    struct Singer: Decodable {
                        let name: String?
                    }
                    let songname: String?
                    let songmid: String?
                    let singer: [Singer]?
                }
                let list: [SongItem]?
            }
            let song: SongClass?
        }
        let data: DataClass?
    }

    private struct LyricResponse: Decodable {
        let retcode: Int?
        let lyric: String?
        /// Aligned translation track (base64-encoded LRC), when QQ has one.
        let trans: String?
    }

    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func fetchLyrics(title: String, artist: String) async throws -> LyricsFetchResult {
        let query = "\(title) \(artist)".trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return .notFound }

        guard let songmid = try await searchSongMid(query: query, title: title, artist: artist) else {
            return .notFound
        }

        return try await downloadLyrics(songmid: songmid)
    }

    private func searchSongMid(query: String, title: String, artist: String) async throws -> String? {
        var components = URLComponents(string: "https://c.y.qq.com/soso/fcgi-bin/client_search_cp")!
        components.queryItems = [
            URLQueryItem(name: "p", value: "1"),
            URLQueryItem(name: "n", value: "5"),
            URLQueryItem(name: "w", value: query),
            URLQueryItem(name: "format", value: "json"),
        ]
        guard let url = components.url else { return nil }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 8
        request.setValue("https://y.qq.com", forHTTPHeaderField: "Referer")
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")

        let (data, resp) = try await session.data(for: request)
        guard let http = resp as? HTTPURLResponse else { throw LyricsProviderError.invalidResponse }
        guard http.statusCode == 200 else { throw LyricsProviderError.httpStatus(http.statusCode) }
        guard let searchData = try? JSONDecoder().decode(SearchResponse.self, from: data),
              let list = searchData.data?.song?.list, !list.isEmpty else {
            return nil
        }

        // Return first non-empty songmid
        for song in list {
            if let mid = song.songmid, !mid.isEmpty {
                return mid
            }
        }
        return nil
    }

    private func downloadLyrics(songmid: String) async throws -> LyricsFetchResult {
        var components = URLComponents(string: "https://c.y.qq.com/lyric/fcgi-bin/fcg_query_lyric_new.fcg")!
        components.queryItems = [
            URLQueryItem(name: "songmid", value: songmid),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "nobase64", value: "0"),
        ]
        guard let url = components.url else { return .notFound }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 8
        request.setValue("https://y.qq.com", forHTTPHeaderField: "Referer")
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")

        let (data, resp) = try await session.data(for: request)
        guard let http = resp as? HTTPURLResponse else { throw LyricsProviderError.invalidResponse }
        guard http.statusCode == 200 else { throw LyricsProviderError.httpStatus(http.statusCode) }
        guard let lyricData = try? JSONDecoder().decode(LyricResponse.self, from: data),
              let b64 = lyricData.lyric, !b64.isEmpty,
              let decodedData = Data(base64Encoded: b64),
              let rawString = String(data: decodedData, encoding: .utf8),
              !rawString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .notFound
        }

        let unescaped = unescapeHTML(rawString)
        let lines = unescaped.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !lines.isEmpty else { return .notFound }

        // QQ's `trans` field is usually base64 LRC but is sometimes plain text;
        // accept either and drop it if empty after unescaping.
        let translation: String? = lyricData.trans.flatMap { raw -> String? in
            guard !raw.isEmpty else { return nil }
            let decoded = Data(base64Encoded: raw).flatMap { String(data: $0, encoding: .utf8) } ?? raw
            let text = unescapeHTML(decoded).trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : text
        }

        let hasTimestamps = lines.contains { $0.range(of: #"\[\d{2}:\d{2}"#, options: .regularExpression) != nil }
        if hasTimestamps {
            return .synced(SyncedLyrics(lrc: unescaped, translation: translation))
        } else {
            return .plain(unescaped)
        }
    }

    private func unescapeHTML(_ string: String) -> String {
        var result = string
        let entities = [
            ("&amp;", "&"),
            ("&lt;", "<"),
            ("&gt;", ">"),
            ("&quot;", "\""),
            ("&#39;", "'"),
            ("&apos;", "'"),
            ("&#58;", ":"),
            ("&#40;", "("),
            ("&#41;", ")"),
            ("&#46;", "."),
            ("&#45;", "-"),
            ("&#32;", " "),
        ]
        for (entity, replacement) in entities {
            result = result.replacingOccurrences(of: entity, with: replacement)
        }
        return result
    }
}
