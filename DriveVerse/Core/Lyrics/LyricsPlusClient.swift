import Foundation

/// Fetches word-by-word time-synced lyrics from the LyricsPlus aggregator.
/// LyricsPlus proxies Apple Music (primary) and Spotify lyric endpoints with
/// no API key and no account required.
///
/// Mirrors tried in order (first success wins):
///   1. https://lyricsplus.binimum.org
///   2. https://lyricsplus.prjktla.workers.dev
///   3. https://lyricsplus-seven.vercel.app
///
/// Response type is "Word" (word-by-word from Apple Music) or "Line" (Spotify).
/// Both are converted to standard LRC text and returned as `.synced`.
struct LyricsPlusClient {

    // MARK: - JSON Models

    private struct LyricsPlusResponse: Decodable {
        let type: String?          // "Word", "Line", "Syllable"
        let lyrics: [LyricsLine]?
    }

    private struct LyricsLine: Decodable {
        let time: Int              // milliseconds from track start
        let text: String
    }

    // MARK: - Mirrors

    private static let mirrors: [String] = [
        "https://lyricsplus.binimum.org",
        "https://lyricsplus.prjktla.workers.dev",
        "https://lyricsplus-seven.vercel.app",
    ]

    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    // MARK: - Public API

    func fetchLyrics(title: String, artist: String, durationMs: Int? = nil) async throws -> LyricsFetchResult {
        guard !title.isEmpty else { return .notFound }

        var lastError: Error?
        for base in Self.mirrors {
            do {
                if let result = try await tryMirror(base: base, title: title, artist: artist, durationMs: durationMs),
                   case .synced = result {
                    return result
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastError = error
            }
        }
        if let lastError { throw lastError }
        return .notFound
    }

    // MARK: - Internals

    private func tryMirror(base: String, title: String, artist: String, durationMs: Int?) async throws -> LyricsFetchResult? {
        var components = URLComponents(string: "\(base)/v2/lyrics/get")!
        var items: [URLQueryItem] = [
            URLQueryItem(name: "title", value: title),
            URLQueryItem(name: "artist", value: artist),
        ]
        if let ms = durationMs {
            items.append(URLQueryItem(name: "duration", value: String(ms / 1000)))
        }
        components.queryItems = items
        guard let url = components.url else { return nil }

        var req = URLRequest(url: url)
        req.timeoutInterval = 10
        req.setValue(
            "DriveVerse/1.0 (iOS; personal lyrics app; github.com/praveetgupta/driveverse)",
            forHTTPHeaderField: "User-Agent"
        )

        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw LyricsProviderError.invalidResponse }
        guard http.statusCode == 200 else { throw LyricsProviderError.httpStatus(http.statusCode) }
        guard let parsed = try? JSONDecoder().decode(LyricsPlusResponse.self, from: data),
              let lines = parsed.lyrics, !lines.isEmpty else {
            return nil
        }

        // Convert millisecond-timestamped lines → standard LRC text
        let lrc = lines
            .filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
            .map { line -> String in
                let ms = line.time
                let totalSec = ms / 1000
                let centisec  = (ms % 1000) / 10
                let minutes   = totalSec / 60
                let seconds   = totalSec % 60
                return String(format: "[%02d:%02d.%02d]%@", minutes, seconds, centisec, line.text)
            }
            .joined(separator: "\n")

        guard !lrc.isEmpty else { return nil }
        return .synced(lrc)
    }
}
