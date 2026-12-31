import Foundation
import Security

/// Keychain storage for the optional Spicy Lyrics client key (`sl_pk_…`).
struct SpicyLyricsKeyStore {
    private let service = "com.praveetgupta.driveverse.spicy"
    private let account = "key"

    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    func load() -> String? {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func save(_ key: String) {
        guard let data = key.data(using: .utf8) else { return }
        SecItemDelete(query as CFDictionary)
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(item as CFDictionary, nil)
    }

    func clear() {
        SecItemDelete(query as CFDictionary)
    }
}

/// Spicy Lyrics catalogue (https://developers.spicylyrics.org). Requires a
/// per-app client key (`sl_pk_…`); dormant until one is configured.
struct SpicyLyricsClient {
    private let session: URLSession
    private let keyProvider: () -> String?
    private let baseURL = URL(string: "https://api.spicylyrics.org")!

    init(
        session: URLSession = .shared,
        keyProvider: @escaping () -> String? = { SpicyLyricsKeyStore().load() }
    ) {
        self.session = session
        self.keyProvider = keyProvider
    }

    func fetchLyrics(
        title: String, artist: String, album: String? = nil, durationMs: Int? = nil
    ) async throws -> LyricsFetchResult {
        let key = keyProvider()?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !key.isEmpty else { throw LyricsProviderError.missingCredential("Spicy Lyrics key") }
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .notFound }
        guard let id = try await searchID(
            title: title, artist: artist, album: album, durationMs: durationMs, key: key
        ) else {
            return .notFound
        }
        let data = try await get(url: baseURL.appendingPathComponent("v1/lyrics/\(id)"), key: key)
        return Self.convert(data: data)
    }

    // MARK: - Requests

    private func searchID(
        title: String, artist: String, album: String?, durationMs: Int?, key: String
    ) async throws -> String? {
        var components = URLComponents(
            url: baseURL.appendingPathComponent("v1/tracks/search"), resolvingAgainstBaseURL: false
        )!
        var items = [URLQueryItem(name: "title", value: title)]
        if !artist.isEmpty { items.append(URLQueryItem(name: "artist", value: artist)) }
        if let album, !album.isEmpty { items.append(URLQueryItem(name: "album", value: album)) }
        if let durationMs, durationMs > 0 {
            items.append(URLQueryItem(name: "duration", value: String(Double(durationMs) / 1000)))
        }
        components.queryItems = items
        guard let url = components.url else { return nil }
        let data = try await get(url: url, key: key)
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let body = root["Body"] as? [String: Any],
              let results = body["Results"] as? [[String: Any]],
              let first = results.first else { return nil }
        if let id = first["id"] as? String, !id.isEmpty { return id }
        if let id = first["id"] as? NSNumber { return id.stringValue }
        return nil
    }

    private func get(url: URL, key: String) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw LyricsProviderError.invalidResponse }
        switch http.statusCode {
        case 200: return data
        case 404: return Data()
        default: throw LyricsProviderError.httpStatus(http.statusCode)
        }
    }

    // MARK: - Parsing (pure, unit-tested)

    /// Converts the API payload (`Body.Content` timed/syllable items or
    /// `Body.Lines` static items) into an LRC document plus an aligned
    /// translation LRC.
    static func convert(data: Data) -> LyricsFetchResult {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let body = root["Body"] as? [String: Any] else { return .notFound }
        let items: [[String: Any]]
        if let content = body["Content"] as? [[String: Any]] {
            items = content
        } else if let lines = body["Lines"] as? [[String: Any]] {
            items = lines
        } else {
            return .notFound
        }

        struct Row {
            let ms: Int
            let text: String
            let translation: String?
        }

        var rows: [Row] = []
        for item in items {
            if (item["Type"] as? String)?.lowercased() == "interlude" { continue }
            guard let text = itemText(item), !text.isEmpty else { continue }
            let start = (item["StartTime"] as? NSNumber)?.doubleValue ?? 0
            let ms = Int((start * 1000).rounded())
            let translated = (item["TranslatedText"] as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            rows.append(Row(ms: ms, text: text, translation: (translated?.isEmpty == false) ? translated : nil))
        }
        guard !rows.isEmpty else { return .notFound }

        let timed = rows.contains { $0.ms > 0 }
        if !timed {
            return .plain(rows.map(\.text).joined(separator: "\n"))
        }

        let lrc = rows.map { lrcLine(ms: $0.ms, text: $0.text) }.joined(separator: "\n")
        let translatedRows = rows.compactMap { row -> (Int, String)? in
            guard let translation = row.translation, translation != row.text else { return nil }
            return (row.ms, translation)
        }
        let translation = translatedRows.isEmpty
            ? nil
            : translatedRows.map { lrcLine(ms: $0.0, text: $0.1) }.joined(separator: "\n")
        return .synced(SyncedLyrics(lrc: lrc, translation: translation))
    }

    private static func lrcLine(ms: Int, text: String) -> String {
        let clamped = max(0, ms)
        let minutes = clamped / 60_000
        let seconds = (clamped / 1000) % 60
        let centis = (clamped % 1000) / 10
        return String(format: "[%02d:%02d.%02d]%@", minutes, seconds, centis, text)
    }

    private static func itemText(_ item: [String: Any]) -> String? {
        if let text = item["Text"] as? String {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        var parts: [String] = []
        func appendSyllables(_ value: Any?) {
            guard let syllables = value as? [[String: Any]] else { return }
            for syllable in syllables {
                if let text = syllable["Text"] as? String { parts.append(text) }
            }
        }
        if let lead = item["Lead"] as? [String: Any] {
            appendSyllables(lead["Syllables"])
        }
        if let background = item["Background"] as? [[String: Any]] {
            for group in background { appendSyllables(group["Syllables"]) }
        }
        let joined = parts.joined().trimmingCharacters(in: .whitespacesAndNewlines)
        return joined.isEmpty ? nil : joined
    }
}
