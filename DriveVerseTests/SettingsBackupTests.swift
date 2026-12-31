import Foundation
import Testing
@testable import DriveVerse

@Suite(.serialized) struct SettingsBackupTests {
    private func makeDefaults() -> (UserDefaults, String) {
        let name = "driveverse-backup-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return (defaults, name)
    }

    private func makeStore() -> (LyricsOverrideStore, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("driveverse-backup-store-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return (LyricsOverrideStore(fileURL: dir.appendingPathComponent("overrides.json")), dir)
    }

    @Test func roundTripRestoresSettingsAndOverrides() throws {
        let (source, sourceName) = makeDefaults()
        defer { source.removePersistentDomain(forName: sourceName) }
        source.set("zh-Hans", forKey: AppLanguage.storageKey)
        source.set(250, forKey: LyricOffset.storageKey)
        source.set(false, forKey: AppModel.showTranslationKey)
        source.set(7.0, forKey: AppModel.pollIntervalKey)
        source.set("spotify", forKey: AppModel.sourcePinKey)
        LyricsProviderSettings.savePriority([.kugou, .qqMusic, .lrclib], to: source)
        LyricsProviderSettings.saveEnabledMap(
            Dictionary(uniqueKeysWithValues: LyricsProvider.allCases.map { ($0, $0 != .netEase) }),
            to: source
        )
        LyricsProviderSettings.setParallelSearchEnabled(false, in: source)

        let overrides = [
            "song|artist|40": LyricsOverride(
                result: .synced("[00:01.00]Manual"), providerName: "QQ Music", savedAt: Date()
            )
        ]
        let data = try #require(SettingsBackup.export(userDefaults: source, overrides: overrides))

        let (target, targetName) = makeDefaults()
        defer { target.removePersistentDomain(forName: targetName) }
        let (store, storeDir) = makeStore()
        defer { try? FileManager.default.removeItem(at: storeDir) }

        #expect(SettingsBackup.importBackup(data, userDefaults: target, overrideStore: store))
        #expect(target.string(forKey: AppLanguage.storageKey) == "zh-Hans")
        #expect(target.integer(forKey: LyricOffset.storageKey) == 250)
        #expect(target.object(forKey: AppModel.showTranslationKey) as? Bool == false)
        #expect(target.double(forKey: AppModel.pollIntervalKey) == 7.0)
        #expect(target.string(forKey: AppModel.sourcePinKey) == "spotify")
        #expect(Array(LyricsProviderSettings.loadPriority(from: target).prefix(3)) == [.kugou, .qqMusic, .lrclib])
        #expect(LyricsProviderSettings.loadEnabledMap(from: target)[.netEase] == false)
        #expect(LyricsProviderSettings.isParallelSearchEnabled(in: target) == false)
        #expect(store.override(for: "song|artist|40")?.providerName == "QQ Music")
    }

    @Test func exportedJSONContainsNoCredentials() throws {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let data = try #require(SettingsBackup.export(userDefaults: defaults, overrides: [:]))
        let text = String(decoding: data, as: UTF8.self)
        #expect(!text.contains("sp_dc"))
        #expect(!text.contains("accessToken"))
        #expect(!text.contains("refreshToken"))
    }

    @Test func rejectsWrongVersionAndLeavesSettingsUntouched() throws {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set("en", forKey: AppLanguage.storageKey)

        let payload = SettingsBackup.Payload(
            version: 99,
            settings: .init(
                appLanguage: "zh-Hans", lyricOffsetMs: 500, showTranslation: false,
                spotifyPollInterval: 5, sourcePin: "spotify", providerPriority: nil,
                providerEnabled: nil, parallelSearch: nil
            ),
            overrides: [:]
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(payload)

        let (store, storeDir) = makeStore()
        defer { try? FileManager.default.removeItem(at: storeDir) }
        #expect(!SettingsBackup.importBackup(data, userDefaults: defaults, overrideStore: store))
        #expect(defaults.string(forKey: AppLanguage.storageKey) == "en")
    }

    @Test func importNormalizesOutOfRangeValues() throws {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }

        let payload = SettingsBackup.Payload(
            version: 1,
            settings: .init(
                appLanguage: "nope", lyricOffsetMs: 9_999, showTranslation: true,
                spotifyPollInterval: 99, sourcePin: "invalid",
                providerPriority: ["kugou", "bogus"], providerEnabled: nil, parallelSearch: nil
            ),
            overrides: [:]
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(payload)

        let (store, storeDir) = makeStore()
        defer { try? FileManager.default.removeItem(at: storeDir) }
        #expect(SettingsBackup.importBackup(data, userDefaults: defaults, overrideStore: store))
        #expect(defaults.integer(forKey: LyricOffset.storageKey) == LyricOffset.maxMs)
        #expect(defaults.double(forKey: AppModel.pollIntervalKey) == 10)
        #expect(defaults.string(forKey: AppLanguage.storageKey) == nil)
        #expect(defaults.string(forKey: AppModel.sourcePinKey) == nil)
        #expect(LyricsProviderSettings.loadPriority(from: defaults).first == .kugou)
    }
}
