import Foundation

/// Musixmatch through the public desktop web API: a short-lived guest token
/// authorises a fuzzy track search and the subtitle (LRC) endpoint. No account
/// or user key is required.
actor MusixmatchLyricsClient {
    private static let base = "https://apic-desktop.musixmatch.com/ws/1.1"
    private static let appID = "web-desktop-app-v1.0"
    private static let tokenLifetime: TimeInterval = 8 * 60

    private let session: URLSession
    private var token: String?
    private var tokenAt: Date?

    init(session: URLSession = .shared) {
        self.session = session
    }

    func fetchLyrics(title: String, artist: String, durationMs: Int? = nil) async throws -> LyricsFetchResult {
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .notFound }
        guard let userToken = try await userToken() else { return .notFound }
        guard let trackID = try await searchTrackID(title: title, artist: artist, userToken: userToken) else {
            return .notFound
        }
        return try await subtitle(trackID: trackID, userToken: userToken)
    }

    // MARK: - Requests

    private func userToken() async throws -> String? {
        if let token, let tokenAt, Date().timeIntervalSince(tokenAt) < Self.tokenLifetime {
            return token
        }
        let url = URL(string: "\(Self.base)/token.get?app_id=\(Self.appID)&user_language=en")!
        let data = try await get(url)
        guard let value = Self.userToken(from: data), !value.isEmpty else { return nil }
        token = value
        tokenAt = Date()
        return value
    }

    private func searchTrackID(title: String, artist: String, userToken: String) async throws -> Int? {
        let query = artist.isEmpty ? title : "\(title) \(artist)"
        var components = URLComponents(string: "\(Self.base)/macro.search")!
        components.queryItems = [
            URLQueryItem(name: "app_id", value: Self.appID),
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "page_size", value: "5"),
            URLQueryItem(name: "page", value: "1"),
            URLQueryItem(name: "s_track_rating", value: "desc"),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "usertoken", value: userToken),
        ]
        guard let url = components.url else { return nil }
        let data = try await get(url)
        return Self.pickTrackID(from: data, title: title)
    }

    private func subtitle(trackID: Int, userToken: String) async throws -> LyricsFetchResult {
        var components = URLComponents(string: "\(Self.base)/track.subtitle.get")!
        components.queryItems = [
            URLQueryItem(name: "app_id", value: Self.appID),
            URLQueryItem(name: "track_id", value: String(trackID)),
            URLQueryItem(name: "subtitle_format", value: "lrc"),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "usertoken", value: userToken),
        ]
        guard let url = components.url else { return .notFound }
        let data = try await get(url)
        guard let body = Self.subtitleBody(from: data), !body.isEmpty else { return .notFound }
        guard !LRCParser.parse(body).isEmpty else { return .notFound }
        return .synced(body)
    }

    private func get(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        request.setValue("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("x-mxm-token-guid=\(UUID().uuidString)", forHTTPHeaderField: "Cookie")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw LyricsProviderError.invalidResponse }
        guard http.statusCode == 200 else { throw LyricsProviderError.httpStatus(http.statusCode) }
        return data
    }

    // MARK: - Pure parsing helpers (unit-tested)

    private static func messageBody(_ data: Data) -> [String: Any]? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let message = root["message"] as? [String: Any],
              let body = message["body"] as? [String: Any] else { return nil }
        return body
    }

    static func userToken(from data: Data) -> String? {
        messageBody(data)?["user_token"] as? String
    }

    static func pickTrackID(from data: Data, title: String) -> Int? {
        guard let body = messageBody(data) else { return nil }
        let list: [[String: Any]]
        if let array = body["track_list"] as? [[String: Any]] {
            list = array
        } else if let wrapper = body["track_list"] as? [String: Any],
                  let array = wrapper["track_list"] as? [[String: Any]] {
            list = array
        } else {
            return nil
        }
        let tracks = list.compactMap { $0["track"] as? [String: Any] }
        guard !tracks.isEmpty else { return nil }
        let wanted = LyricsMatcher.normalizeTitle(title)
        let chosen = tracks.first { track in
            let name = LyricsMatcher.normalizeTitle(track["track_name"] as? String ?? "")
            return !wanted.isEmpty && (name == wanted || name.contains(wanted) || wanted.contains(name))
        } ?? tracks.first
        return (chosen?["track_id"] as? NSNumber)?.intValue
    }

    static func subtitleBody(from data: Data) -> String? {
        guard let body = messageBody(data),
              let subtitle = body["subtitle"] as? [String: Any] else { return nil }
        return subtitle["subtitle_body"] as? String
    }
}
