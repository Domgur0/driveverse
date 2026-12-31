import Foundation

/// A per-track manual lyrics override (picked from manual search or an
/// imported `.lrc` file). Overrides take precedence over cache and providers.
struct LyricsOverride: Codable, Equatable {
    let result: LyricsFetchResult
    let providerName: String
    let savedAt: Date
}

/// JSON-backed store of manual lyric overrides, keyed by track signature
/// (see `LyricsMatcher.signature`).
final class LyricsOverrideStore {
    private static let version = 1

    private struct Payload: Codable {
        let version: Int
        let overrides: [String: LyricsOverride]
    }

    private let fileURL: URL
    private var cache: [String: LyricsOverride]?

    init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let dir = FileManager.default
                .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("DriveVerse", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            self.fileURL = dir.appendingPathComponent("lyrics-overrides.json")
        }
    }

    func override(for signature: String) -> LyricsOverride? {
        load()[signature]
    }

    func set(_ override: LyricsOverride, for signature: String) {
        var values = load()
        values[signature] = override
        save(values)
    }

    func remove(for signature: String) {
        var values = load()
        guard values.removeValue(forKey: signature) != nil else { return }
        save(values)
    }

    func all() -> [String: LyricsOverride] {
        load()
    }

    func replaceAll(_ map: [String: LyricsOverride]) {
        save(map)
    }

    private func load() -> [String: LyricsOverride] {
        if let cache { return cache }
        guard let data = try? Data(contentsOf: fileURL),
              let payload = try? JSONDecoder().decode(Payload.self, from: data),
              payload.version == Self.version else {
            cache = [:]
            return [:]
        }
        cache = payload.overrides
        return payload.overrides
    }

    private func save(_ values: [String: LyricsOverride]) {
        cache = values
        let payload = Payload(version: Self.version, overrides: values)
        guard let data = try? JSONEncoder().encode(payload) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
