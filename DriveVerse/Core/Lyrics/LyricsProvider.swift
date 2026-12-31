import Foundation

/// Supported lyrics providers.
enum LyricsProvider: String, CaseIterable, Identifiable, Codable {
    case local = "local"
    case lyricsPlus = "lyricsplus"
    case kugou = "kugou"
    case qqMusic = "qqmusic"
    case lrclib = "lrclib"
    case spotify = "spotify"
    case netEase = "netease"
    case betterLyrics = "betterLyrics"
    case musixmatch = "musixmatch"
    case amll = "amll"
    case spicy = "spicy"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .local: return "Local .lrc Files"
        case .lyricsPlus: return "LyricsPlus (Apple Music)"
        case .kugou: return "Kugou Music (酷狗音乐)"
        case .qqMusic: return "QQ Music (QQ音乐)"
        case .lrclib: return "LRCLIB"
        case .spotify: return "Spotify (Private API)"
        case .netEase: return "NetEase Music"
        case .betterLyrics: return "Better Lyrics"
        case .musixmatch: return "Musixmatch"
        case .amll: return "AMLL (Melisma)"
        case .spicy: return "Spicy Lyrics"
        }
    }

    var shortName: String {
        switch self {
        case .local: return "Local"
        case .lyricsPlus: return "LyricsPlus"
        case .kugou: return "Kugou"
        case .qqMusic: return "QQ Music"
        case .lrclib: return "LRCLIB"
        case .spotify: return "Spotify"
        case .netEase: return "NetEase"
        case .betterLyrics: return "Better Lyrics"
        case .musixmatch: return "Musixmatch"
        case .amll: return "AMLL"
        case .spicy: return "Spicy"
        }
    }

    var badgeName: String {
        switch self {
        case .local: return "Local File"
        case .lyricsPlus: return "LyricsPlus"
        case .kugou: return "Kugou"
        case .qqMusic: return "QQ Music"
        case .lrclib: return "LRCLIB"
        case .spotify: return "Spotify"
        case .netEase: return "NetEase"
        case .betterLyrics: return "BetterLyrics"
        case .musixmatch: return "Musixmatch"
        case .amll: return "AMLL"
        case .spicy: return "Spicy"
        }
    }

    var statusDescription: String {
        switch self {
        case .local:
            return "Documents/Lyrics folder on device. Place any .lrc file here for 100% offline match."
        case .lyricsPlus:
            return "Proxies Apple Music word-by-word lyrics (highest quality). No key required. Falls back across 3 mirrors."
        case .kugou:
            return "Public Kugou API. Huge catalog of synced lyrics for J-POP, anime & idols. No key required."
        case .qqMusic:
            return "QQ Music (Tencent). Vast streaming library with synced lyrics for J-POP and Japanese idols. No key required."
        case .lrclib:
            return "Active public community API. Excellent for mainstream and western tracks."
        case .spotify:
            return "Private spclient API. Official Web API has no lyrics endpoint. Requires sp_dc cookie."
        case .netEase:
            return "Legacy web search API. Generous catalog; queried as fallback to avoid regional rate-limiting."
        case .betterLyrics:
            return "Kugou-backed mirror. Requires API key for uncached queries (returns 401 without key)."
        case .musixmatch:
            return "Public desktop web API with a short-lived guest token. No account or key needed."
        case .amll:
            return "AMLL TTML DB — community word-timed lyrics keyed by Spotify track ID. Only fires when the track carries a Spotify id."
        case .spicy:
            return "Spicy Lyrics catalogue. Requires your own client key (sl_pk_…) from developers.spicylyrics.org; dormant until configured."
        }
    }

    /// Whether this provider has strict API rate limits, IP restrictions, or quota limits.
    /// In parallel mode, rate-limited providers are queried only as fallbacks when
    /// generous primary providers do not return synced lyrics.
    var isRateLimitedOrRestricted: Bool {
        switch self {
        case .lrclib, .netEase, .betterLyrics, .spotify, .musixmatch, .spicy:
            return true
        case .qqMusic, .kugou, .lyricsPlus, .local, .amll:
            return false
        }
    }

    static var defaultPriority: [LyricsProvider] {
        [
            .qqMusic, .kugou, .lyricsPlus, .amll, .local,
            .lrclib, .netEase, .musixmatch, .spotify, .betterLyrics, .spicy,
        ]
    }
}

/// Errors a provider client can throw so the diagnostics page can explain a
/// miss (HTTP status, malformed body, missing credential).
enum LyricsProviderError: Error, LocalizedError, Equatable {
    case httpStatus(Int)
    case invalidResponse
    case missingCredential(String)

    var errorDescription: String? {
        switch self {
        case .httpStatus(let code): return "HTTP \(code)"
        case .invalidResponse: return "Invalid response"
        case .missingCredential(let name): return "Missing credential: \(name)"
        }
    }
}

/// The result of a lyrics lookup including provenance and provider attempt history.
struct LyricsFetchOutcome: Equatable {
    let result: LyricsFetchResult
    /// The provider that successfully fulfilled the request (nil if from cache or not found).
    let provider: LyricsProvider?
    /// User-facing description of where lyrics were retrieved from (e.g. "Kugou", "Cache", "Not found").
    let sourceDescription: String
    /// The sequence of providers that were attempted in order.
    let attemptedProviders: [LyricsProvider]
    /// True when the result came from a manual per-track override.
    let isManualOverride: Bool

    init(
        result: LyricsFetchResult,
        provider: LyricsProvider?,
        sourceDescription: String,
        attemptedProviders: [LyricsProvider] = [],
        isManualOverride: Bool = false
    ) {
        self.result = result
        self.provider = provider
        self.sourceDescription = sourceDescription
        self.attemptedProviders = attemptedProviders
        self.isManualOverride = isManualOverride
    }
}

/// Manages persisted lyrics provider priority and enabled state.
final class LyricsProviderSettings {
    static let priorityKey = "lyricsProviderPriority"
    static let enabledKey = "lyricsProviderEnabled"
    static let parallelSearchKey = "lyricsParallelSearchEnabled"

    static func isParallelSearchEnabled(in defaults: UserDefaults = .standard) -> Bool {
        if defaults.object(forKey: parallelSearchKey) == nil {
            return true // Default: Enabled for blazing speed
        }
        return defaults.bool(forKey: parallelSearchKey)
    }

    static func setParallelSearchEnabled(_ enabled: Bool, in defaults: UserDefaults = .standard) {
        defaults.set(enabled, forKey: parallelSearchKey)
    }

    static func loadPriority(from defaults: UserDefaults = .standard) -> [LyricsProvider] {
        guard let saved = defaults.stringArray(forKey: priorityKey) else {
            return LyricsProvider.defaultPriority
        }
        var providers = saved.compactMap(LyricsProvider.init(rawValue:))
        // Ensure all known providers exist even if new ones were added
        for p in LyricsProvider.allCases where !providers.contains(p) {
            providers.append(p)
        }
        return providers
    }

    static func savePriority(_ order: [LyricsProvider], to defaults: UserDefaults = .standard) {
        let raw = order.map(\.rawValue)
        defaults.set(raw, forKey: priorityKey)
    }

    static func loadEnabledMap(from defaults: UserDefaults = .standard) -> [LyricsProvider: Bool] {
        guard let saved = defaults.dictionary(forKey: enabledKey) as? [String: Bool] else {
            // Default all enabled
            return Dictionary(uniqueKeysWithValues: LyricsProvider.allCases.map { ($0, true) })
        }
        var map: [LyricsProvider: Bool] = [:]
        for p in LyricsProvider.allCases {
            map[p] = saved[p.rawValue] ?? true
        }
        return map
    }

    static func saveEnabledMap(_ map: [LyricsProvider: Bool], to defaults: UserDefaults = .standard) {
        let stringKeyed = Dictionary(uniqueKeysWithValues: map.map { ($0.key.rawValue, $0.value) })
        defaults.set(stringKeyed, forKey: enabledKey)
    }

    static func loadEffectiveOrder(from defaults: UserDefaults = .standard) -> [LyricsProvider] {
        let priority = loadPriority(from: defaults)
        let enabled = loadEnabledMap(from: defaults)
        return priority.filter { enabled[$0] ?? true }
    }
}
