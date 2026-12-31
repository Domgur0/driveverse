import Foundation

/// Versioned backup of non-secret settings plus manual lyric overrides.
/// Credentials (Spotify OAuth token, `sp_dc` / Bearer token) live in the
/// Keychain and are deliberately never exported.
enum SettingsBackup {
    static let version = 1
    static let defaultFilename = "DriveVerse-Settings"

    struct Payload: Codable {
        var version: Int
        var settings: Settings
        var overrides: [String: LyricsOverride]

        struct Settings: Codable {
            var appLanguage: String?
            var lyricOffsetMs: Int?
            var showTranslation: Bool?
            var spotifyPollInterval: Double?
            var sourcePin: String?
            var providerPriority: [String]?
            var providerEnabled: [String: Bool]?
            var parallelSearch: Bool?
        }
    }

    static func export(
        userDefaults: UserDefaults = .standard,
        overrides: [String: LyricsOverride]
    ) -> Data? {
        let defaults = userDefaults
        let settings = Payload.Settings(
            appLanguage: defaults.string(forKey: AppLanguage.storageKey),
            lyricOffsetMs: defaults.object(forKey: LyricOffset.storageKey) == nil
                ? nil
                : LyricOffset.normalize(defaults.integer(forKey: LyricOffset.storageKey)),
            showTranslation: defaults.object(forKey: AppModel.showTranslationKey) as? Bool,
            spotifyPollInterval: defaults.object(forKey: AppModel.pollIntervalKey) as? Double,
            sourcePin: defaults.string(forKey: AppModel.sourcePinKey),
            providerPriority: defaults.stringArray(forKey: LyricsProviderSettings.priorityKey),
            providerEnabled: defaults.dictionary(forKey: LyricsProviderSettings.enabledKey) as? [String: Bool],
            parallelSearch: defaults.object(forKey: LyricsProviderSettings.parallelSearchKey) as? Bool
        )
        let payload = Payload(version: version, settings: settings, overrides: overrides)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(payload)
    }

    /// Decodes and validates the backup first, then writes everything. Returns
    /// false (leaving settings untouched) when the data or version is invalid.
    static func importBackup(
        _ data: Data,
        userDefaults: UserDefaults = .standard,
        overrideStore: LyricsOverrideStore
    ) -> Bool {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let payload = try? decoder.decode(Payload.self, from: data),
              payload.version == version else { return false }

        let defaults = userDefaults
        let s = payload.settings

        if let language = s.appLanguage, AppLanguage(rawValue: language) != nil {
            defaults.set(language, forKey: AppLanguage.storageKey)
        }
        if let offset = s.lyricOffsetMs {
            defaults.set(LyricOffset.normalize(offset), forKey: LyricOffset.storageKey)
        }
        if let show = s.showTranslation {
            defaults.set(show, forKey: AppModel.showTranslationKey)
        }
        if let poll = s.spotifyPollInterval {
            defaults.set(min(10, max(3, poll)), forKey: AppModel.pollIntervalKey)
        }
        if let pin = s.sourcePin, SourcePin(rawValue: pin) != nil {
            defaults.set(pin, forKey: AppModel.sourcePinKey)
        }
        if let priority = s.providerPriority {
            let valid = priority.compactMap { LyricsProvider(rawValue: $0) }
            if !valid.isEmpty {
                LyricsProviderSettings.savePriority(valid, to: defaults)
            }
        }
        if let enabled = s.providerEnabled {
            var map: [LyricsProvider: Bool] = [:]
            for provider in LyricsProvider.allCases {
                map[provider] = enabled[provider.rawValue] ?? true
            }
            LyricsProviderSettings.saveEnabledMap(map, to: defaults)
        }
        if let parallel = s.parallelSearch {
            LyricsProviderSettings.setParallelSearchEnabled(parallel, in: defaults)
        }

        overrideStore.replaceAll(payload.overrides)
        return true
    }
}
