import SwiftUI

/// In-app language override, persisted in UserDefaults and applied to the
/// root view's locale environment. `.system` follows the device language.
enum AppLanguage: String, CaseIterable, Identifiable {
    case system
    case simplifiedChinese = "zh-Hans"
    case english = "en"

    /// UserDefaults key shared by @AppStorage and the non-view code that
    /// resolves localized strings (errors, Live Activity placeholder).
    static let storageKey = "appLanguage"

    var id: String { rawValue }

    /// Locale used for bundle lookups. `.current` follows the system.
    var locale: Locale {
        switch self {
        case .system: return .current
        case .simplifiedChinese: return Locale(identifier: "zh-Hans")
        case .english: return Locale(identifier: "en")
        }
    }

    /// Native name shown in the picker — each option is written in its own
    /// language, so only the "Follow System" option needs translating.
    var displayName: LocalizedStringKey {
        switch self {
        case .system: return "Follow System"
        case .simplifiedChinese: return "简体中文"
        case .english: return "English"
        }
    }

    /// The currently stored choice (used by non-SwiftUI code).
    static var current: AppLanguage {
        AppLanguage(rawValue: UserDefaults.standard.string(forKey: storageKey) ?? "") ?? .system
    }

    static var currentLocale: Locale { current.locale }
}
