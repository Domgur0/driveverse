import Foundation

struct LRCLIBResponse: Codable, Equatable {
    let id: Int?
    let trackName: String?
    let artistName: String?
    let albumName: String?
    /// Seconds.
    let duration: Double?
    let instrumental: Bool?
    let plainLyrics: String?
    let syncedLyrics: String?
}

/// A synced lyric document: raw LRC text plus the provider's aligned
/// translation track (also LRC), when one was returned.
struct SyncedLyrics: Codable, Equatable {
    let lrc: String
    let translation: String?
    /// Aligned romanization track (pinyin / romaji), when the provider has one.
    let romanization: String?

    init(lrc: String, translation: String? = nil, romanization: String? = nil) {
        self.lrc = lrc
        self.translation = translation
        self.romanization = romanization
    }
}

enum LyricsFetchResult: Codable, Equatable {
    /// Raw LRC text — parse with LRCParser.
    case synced(SyncedLyrics)
    /// Un-synced lyrics — display without highlighting.
    case plain(String)
    case instrumental
    case notFound
}

extension LyricsFetchResult {
    /// Convenience for providers that only have the main LRC track.
    static func synced(_ lrc: String) -> LyricsFetchResult {
        .synced(SyncedLyrics(lrc: lrc))
    }
}

/// LRCLIB (https://lrclib.net) client. No API key; identifies itself with a
/// descriptive User-Agent per LRCLIB's request.
struct LRCLIBClient {
    enum ClientError: Error, LocalizedError, Equatable {
        case badStatus(Int)

        var errorDescription: String? {
            switch self {
            case .badStatus(let code): return "HTTP \(code)"
            }
        }
    }

    static let userAgent = "DriveVerse/1.0 personal project"

    private let session: URLSession
    private let baseURL: URL

    init(session: URLSession = .shared, baseURL: URL = URL(string: "https://lrclib.net")!) {
        self.session = session
        self.baseURL = baseURL
    }

    /// Fallback chain per CLAUDE.md §4.7:
    /// `/api/get` with album → `/api/get` without album → `/api/search`
    /// (best result = duration within ±3 s and normalized title match).
    func fetchLyrics(title: String, artist: String, album: String?, durationMs: Int?) async throws -> LyricsFetchResult {
        let normTitle = LyricsMatcher.normalizeTitle(title)
        let normArtist = LyricsMatcher.normalizeArtist(artist)
        let normAlbum = album.map { LyricsMatcher.normalizeTitle($0) }
        let durationSec = durationMs.map { Int((Double($0) / 1000).rounded()) }

        if let hit = try await get(track: normTitle, artist: normArtist, album: normAlbum, duration: durationSec) {
            return Self.result(from: hit)
        }
        if normAlbum != nil,
           let hit = try await get(track: normTitle, artist: normArtist, album: nil, duration: durationSec) {
            return Self.result(from: hit)
        }
        let candidates = try await search(track: normTitle, artist: normArtist)
        if let best = LyricsMatcher.bestMatch(from: candidates, title: title, durationMs: durationMs) {
            return Self.result(from: best)
        }
        return .notFound
    }

    static func result(from response: LRCLIBResponse) -> LyricsFetchResult {
        if response.instrumental == true { return .instrumental }
        if let synced = response.syncedLyrics, !synced.isEmpty { return .synced(synced) }
        if let plain = response.plainLyrics, !plain.isEmpty { return .plain(plain) }
        return .notFound
    }

    // MARK: - Requests

    private func get(track: String, artist: String, album: String?, duration: Int?) async throws -> LRCLIBResponse? {
        var items = [
            URLQueryItem(name: "track_name", value: track),
            URLQueryItem(name: "artist_name", value: artist),
        ]
        if let album {
            items.append(URLQueryItem(name: "album_name", value: album))
        }
        if let duration {
            items.append(URLQueryItem(name: "duration", value: String(duration)))
        }
        guard let data = try await perform(path: "/api/get", queryItems: items) else { return nil }
        return try JSONDecoder().decode(LRCLIBResponse.self, from: data)
    }

    private func search(track: String, artist: String) async throws -> [LRCLIBResponse] {
        let items = [
            URLQueryItem(name: "track_name", value: track),
            URLQueryItem(name: "artist_name", value: artist),
        ]
        guard let data = try await perform(path: "/api/search", queryItems: items) else { return [] }
        return try JSONDecoder().decode([LRCLIBResponse].self, from: data)
    }

    /// Returns nil on 404 (drives the fallback chain), throws on other errors.
    private func perform(path: String, queryItems: [URLQueryItem]) async throws -> Data? {
        var comps = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        comps.queryItems = queryItems
        var request = URLRequest(url: comps.url!)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        switch http.statusCode {
        case 200: return data
        case 404: return nil
        default: throw ClientError.badStatus(http.statusCode)
        }
    }
}

/// Best-effort fallback to Better Lyrics' free Kugou-backed endpoint.
/// Cached matches can be returned without a key; uncached requests may be
/// rejected, in which case LRCLIB remains the source of record.
struct BetterLyricsClient {
    enum ClientError: Error, LocalizedError {
        case badStatus(Int)

        var errorDescription: String? {
            switch self {
            case .badStatus(let code): return "HTTP \(code)"
            }
        }
    }

    private struct Response: Decodable {
        let lyrics: String?
    }

    private let session: URLSession
    private let endpoint = URL(string: "https://api.betterlyrics.org/kugou/getLyrics")!

    init(session: URLSession = .shared) {
        self.session = session
    }

    func fetchLyrics(title: String, artist: String, album: String?, durationMs: Int?) async throws -> LyricsFetchResult {
        guard let durationMs, durationMs > 0 else { return .notFound }
        let duration = Int((Double(durationMs) / 1000).rounded())
        guard let album, (1...3600).contains(duration) else { return .notFound }

        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "s", value: title.trimmingCharacters(in: .whitespacesAndNewlines)),
            URLQueryItem(name: "a", value: artist.trimmingCharacters(in: .whitespacesAndNewlines)),
            URLQueryItem(name: "al", value: album.trimmingCharacters(in: .whitespacesAndNewlines)),
            URLQueryItem(name: "d", value: String(duration)),
        ]
        var request = URLRequest(url: components.url!)
        request.timeoutInterval = 12

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        switch http.statusCode {
        case 200:
            let result = try JSONDecoder().decode(Response.self, from: data)
            guard let lyrics = result.lyrics?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !lyrics.isEmpty else { return .notFound }
            return .synced(lyrics)
        case 401, 404:
            // No cached match or the provider requires a key for this track.
            return .notFound
        default:
            throw ClientError.badStatus(http.statusCode)
        }
    }
}

/// Best-effort direct lookup against NetEase Cloud Music's undocumented web
/// endpoints. This is not a stable or officially supported API.
struct NetEaseLyricsClient {
    enum ClientError: Error, LocalizedError {
        case badStatus(Int)

        var errorDescription: String? {
            switch self {
            case .badStatus(let code): return "HTTP \(code)"
            }
        }
    }

    private struct SearchResponse: Decodable {
        struct Result: Decodable {
            let songs: [Song]?
        }
        let result: Result?
    }

    private struct Song: Decodable {
        struct Artist: Decodable { let name: String? }
        let id: Int
        let name: String
        let artists: [Artist]?
        let duration: Int?

        enum CodingKeys: String, CodingKey {
            case id, name, artists = "ar", duration = "dt"
        }
    }

    private struct LyricsResponse: Decodable {
        struct Lyrics: Decodable { let lyric: String? }
        let lrc: Lyrics?
        /// Aligned translation track, when NetEase has one.
        let tlyric: Lyrics?
        /// Aligned romanization track (pinyin / romaji), when NetEase has one.
        let romalrc: Lyrics?
    }

    private let session: URLSession
    private let baseURL = URL(string: "https://music.163.com")!

    init(session: URLSession = .shared) {
        self.session = session
    }

    func fetchLyrics(title: String, artist: String, durationMs: Int?) async throws -> LyricsFetchResult {
        let query = "\(title) \(artist)"
        guard let songs = try await search(query: query),
              let song = bestMatch(songs, title: title, artist: artist, durationMs: durationMs) else {
            return .notFound
        }

        var components = URLComponents(url: baseURL.appendingPathComponent("api/song/lyric"), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "id", value: String(song.id)),
            URLQueryItem(name: "lv", value: "1"),
            URLQueryItem(name: "kv", value: "1"),
            URLQueryItem(name: "tv", value: "-1"),
            URLQueryItem(name: "rv", value: "-1"),
        ]
        guard let url = components.url else { return .notFound }
        let data = try await get(url)
        let response = try JSONDecoder().decode(LyricsResponse.self, from: data)
        guard let lyric = response.lrc?.lyric?.trimmingCharacters(in: .whitespacesAndNewlines),
              !lyric.isEmpty else { return .notFound }
        let translation = response.tlyric?.lyric?.trimmingCharacters(in: .whitespacesAndNewlines)
        let romanization = response.romalrc?.lyric?.trimmingCharacters(in: .whitespacesAndNewlines)
        return .synced(SyncedLyrics(
            lrc: lyric,
            translation: translation?.isEmpty == false ? translation : nil,
            romanization: romanization?.isEmpty == false ? romanization : nil
        ))
    }

    private func search(query: String) async throws -> [Song]? {
        var components = URLComponents(url: baseURL.appendingPathComponent("api/search/get/web"), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "s", value: query),
            URLQueryItem(name: "type", value: "1"),
            URLQueryItem(name: "limit", value: "10"),
            URLQueryItem(name: "total", value: "true"),
        ]
        guard let url = components.url else { return nil }
        let data = try await get(url)
        // NetEase frequently returns an encrypted string for 'result' on overseas or web requests.
        // If decoding fails, treat gracefully as nil.
        guard let response = try? JSONDecoder().decode(SearchResponse.self, from: data) else {
            return nil
        }
        return response.result?.songs
    }

    private func bestMatch(_ songs: [Song], title: String, artist: String, durationMs: Int?) -> Song? {
        let wantedTitle = LyricsMatcher.normalizeTitle(title)
        let wantedArtist = LyricsMatcher.normalizeArtist(artist)
        return songs.first { song in
            guard LyricsMatcher.normalizeTitle(song.name) == wantedTitle else { return false }
            let songArtists = (song.artists ?? []).compactMap(\.name).map(LyricsMatcher.normalizeArtist)
            guard songArtists.contains(where: { $0 == wantedArtist || $0.contains(wantedArtist) || wantedArtist.contains($0) }) else { return false }
            if let durationMs, let duration = song.duration, abs(duration - durationMs) > 8_000 { return false }
            return true
        }
    }

    private func get(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.setValue("Mozilla/5.0 DriveVerse", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard http.statusCode == 200 else { throw ClientError.badStatus(http.statusCode) }
        return data
    }
}

/// Manages Spotify client-token acquisition and caching.
actor SpotifyClientTokenManager {
    static let shared = SpotifyClientTokenManager()
    private var cachedToken: String?
    private var expiresAt: Date?
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func getClientToken() async -> String? {
        if let cachedToken, let expiresAt, Date().addingTimeInterval(300) < expiresAt {
            return cachedToken
        }
        guard let url = URL(string: "https://clienttoken.spotify.com/v1/clienttoken") else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 8
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("https://open.spotify.com", forHTTPHeaderField: "Origin")

        let body: [String: Any] = [
            "client_data": [
                "client_version": "1.3.8.509.g26b6eac7300d",
                "client_id": "d8a5ed958d274c2e8ee717e6a4b0971d",
                "js_sdk_data": [
                    "device_brand": "Apple",
                    "device_model": "iPhone",
                    "os": "iOS",
                    "os_version": "18.0",
                    "device_id": UUID().uuidString.lowercased(),
                    "device_type": "phone"
                ]
            ]
        ]
        guard let httpBody = try? JSONSerialization.data(withJSONObject: body) else { return nil }
        req.httpBody = httpBody

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let granted = root["granted_token"] as? [String: Any],
              let token = granted["token"] as? String else {
            return nil
        }

        let seconds = (granted["expires_after_seconds"] as? Double) ?? 1209600
        self.cachedToken = token
        self.expiresAt = Date().addingTimeInterval(seconds)
        return token
    }
}

/// Uses Spotify's Web Player color-lyrics endpoint. This endpoint is private,
/// undocumented and requires both a Bearer token and a client-token.
/// The access token or sp_dc session cookie is read from Keychain.
struct SpotifyColorLyricsClient {
    enum TokenVerificationResult: Equatable {
        case valid(username: String)
        case expired
        case invalid
        case networkError
    }

    private struct TokenResponse: Decodable {
        let accessToken: String?
    }

    private struct Response: Decodable {
        struct Lyrics: Decodable {
            struct Line: Decodable {
                let startTimeMs: String
                let words: String
            }
            let syncType: String?
            let lines: [Line]?
        }
        let lyrics: Lyrics?
    }

    private let session: URLSession
    private let cookieStore: SpotifyWebCookieStore
    private let tokenManager: SpotifyClientTokenManager
    private let baseURL = URL(string: "https://spclient.wg.spotify.com/color-lyrics/v2/track")!

    init(
        session: URLSession = .shared,
        cookieStore: SpotifyWebCookieStore = SpotifyWebCookieStore(),
        tokenManager: SpotifyClientTokenManager = SpotifyClientTokenManager.shared
    ) {
        self.session = session
        self.cookieStore = cookieStore
        self.tokenManager = tokenManager
    }

    func verifyToken(input: String) async -> TokenVerificationResult {
        let clean = input.replacingOccurrences(of: "Bearer ", with: "")
                         .trimmingCharacters(in: .whitespacesAndNewlines)
                         .trimmingCharacters(in: CharacterSet(charactersIn: "\"\'"))
        guard !clean.isEmpty else { return .invalid }

        guard let url = URL(string: "https://api.spotify.com/v1/me") else { return .invalid }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 8
        req.setValue("Bearer \(clean)", forHTTPHeaderField: "Authorization")

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse else {
            return .networkError
        }

        if http.statusCode == 200 {
            if let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let name = (root["display_name"] as? String) ?? (root["id"] as? String) {
                return .valid(username: name)
            }
            return .valid(username: "Spotify User")
        } else if http.statusCode == 401 {
            let body = String(data: data, encoding: .utf8) ?? ""
            if body.contains("expired") || body.contains("Expired") {
                return .expired
            }
            return .invalid
        }
        return .invalid
    }

    func fetchLyrics(
        trackID: String?,
        title: String? = nil,
        artist: String? = nil
    ) async throws -> LyricsFetchResult {
        guard let rawInput = cookieStore.load()?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawInput.isEmpty else { return .notFound }

        let bearerToken: String?
        if rawInput.hasPrefix("BQ") || rawInput.contains("Bearer ") {
            bearerToken = rawInput.replacingOccurrences(of: "Bearer ", with: "")
                                  .trimmingCharacters(in: .whitespacesAndNewlines)
                                  .trimmingCharacters(in: CharacterSet(charactersIn: "\"\'"))
        } else if let token = await fetchWebPlayerAccessToken(cookie: rawInput) {
            bearerToken = token
        } else {
            bearerToken = nil
        }

        var resolvedTrackID = trackID
        // If trackID is missing (e.g. playing via Apple Music or without Spotify OAuth in DriveVerse),
        // try searching Spotify for trackID if we have title, artist, and a valid bearer token.
        if (resolvedTrackID == nil || resolvedTrackID?.isEmpty == true),
           let title, !title.isEmpty,
           let bearer = bearerToken {
            resolvedTrackID = await searchTrackID(title: title, artist: artist ?? "", bearerToken: bearer)
        }

        guard let finalTrackID = resolvedTrackID, !finalTrackID.isEmpty else { return .notFound }

        var components = URLComponents(url: baseURL.appendingPathComponent(finalTrackID), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "vocalRemoval", value: "false"),
            URLQueryItem(name: "market", value: "from_token"),
        ]
        guard let url = components.url else { return .notFound }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 12
        request.setValue("WebPlayer", forHTTPHeaderField: "app-platform")
        request.setValue("1.3.8.509.g26b6eac7300d", forHTTPHeaderField: "spotify-app-version")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("https://open.spotify.com/", forHTTPHeaderField: "Origin")
        request.setValue("https://open.spotify.com/", forHTTPHeaderField: "Referer")
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")

        // Attach client-token
        if let clientToken = await tokenManager.getClientToken() {
            request.setValue(clientToken, forHTTPHeaderField: "client-token")
        }

        if let bearer = bearerToken {
            request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")
        } else {
            // Fallback: send cookie directly
            request.setValue("sp_dc=\(rawInput)", forHTTPHeaderField: "Cookie")
        }

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            return .notFound
        }

        guard let http = response as? HTTPURLResponse else { return .notFound }
        guard http.statusCode == 200 else { return .notFound }
        guard let payload = try? JSONDecoder().decode(Response.self, from: data),
              let lyrics = payload.lyrics,
              let lines = lyrics.lines,
              !lines.isEmpty else { return .notFound }

        if lyrics.syncType == "LINE_SYNCED" {
            let formatted = lines.compactMap { line -> String? in
                guard let milliseconds = Int(line.startTimeMs), !line.words.isEmpty else { return nil }
                let minutes = milliseconds / 60_000
                let seconds = (milliseconds / 1_000) % 60
                let fraction = milliseconds % 1_000
                return String(format: "[%02d:%02d.%03d]%@", minutes, seconds, fraction, line.words)
            }
            guard !formatted.isEmpty else { return .notFound }
            return .synced(formatted.joined(separator: "\n"))
        } else {
            // UNSYNCED plain lyrics
            let plainWords = lines.map(\.words).filter { !$0.isEmpty }
            guard !plainWords.isEmpty else { return .notFound }
            return .plain(plainWords.joined(separator: "\n"))
        }
    }

    private func searchTrackID(title: String, artist: String, bearerToken: String) async -> String? {
        if let id = await querySpotifySearch(query: "track:\(title) artist:\(artist)", bearerToken: bearerToken) {
            return id
        }
        return await querySpotifySearch(query: "\(title) \(artist)", bearerToken: bearerToken)
    }

    private func querySpotifySearch(query: String, bearerToken: String) async -> String? {
        var components = URLComponents(string: "https://api.spotify.com/v1/search")!
        components.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "type", value: "track"),
            URLQueryItem(name: "limit", value: "3"),
        ]
        guard let url = components.url else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 8
        request.setValue("Bearer \(bearerToken)", forHTTPHeaderField: "Authorization")
        guard let (data, resp) = try? await session.data(for: request),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tracks = root["tracks"] as? [String: Any],
              let items = tracks["items"] as? [[String: Any]],
              let first = items.first,
              let id = first["id"] as? String else {
            return nil
        }
        return id
    }

    private func fetchWebPlayerAccessToken(cookie: String) async -> String? {
        guard let tokenURL = URL(string: "https://open.spotify.com/api/token?reason=transport&productType=web-player") else {
            return nil
        }
        var tokenReq = URLRequest(url: tokenURL)
        tokenReq.timeoutInterval = 8
        tokenReq.setValue("sp_dc=\(cookie)", forHTTPHeaderField: "Cookie")
        tokenReq.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        tokenReq.setValue("https://open.spotify.com/", forHTTPHeaderField: "Referer")
        guard let (data, resp) = try? await session.data(for: tokenReq),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let parsed = try? JSONDecoder().decode(TokenResponse.self, from: data),
              let token = parsed.accessToken, !token.isEmpty else {
            return nil
        }
        return token
    }
}
