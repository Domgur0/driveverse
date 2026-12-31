import Foundation

/// Checks the device's Documents/Lyrics directory for matching local .lrc files.
/// Ideal for personal sideloaded songs, indie/underground idols, and tracks not on public databases.
struct LocalLRCClient {
    private let directories: [URL]

    init(directory: URL? = nil) {
        if let directory {
            self.directories = [directory]
        } else {
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
            let lyricsDir = docs.appendingPathComponent("Lyrics", isDirectory: true)
            try? FileManager.default.createDirectory(at: lyricsDir, withIntermediateDirectories: true)
            self.directories = [lyricsDir, docs]
        }
    }

    func fetchLyrics(title: String, artist: String) -> LyricsFetchResult {
        let normTitle = LyricsMatcher.normalizeTitle(title).lowercased()
        let normArtist = LyricsMatcher.normalizeArtist(artist).lowercased()

        for directory in directories {
            guard FileManager.default.fileExists(atPath: directory.path) else { continue }

            guard let enumerator = FileManager.default.enumerator(
                at: directory,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            for case let fileURL as URL in enumerator {
                guard fileURL.pathExtension.lowercased() == "lrc" else { continue }
                let filename = fileURL.deletingPathExtension().lastPathComponent.lowercased()

                // Matches patterns like "Title - Artist.lrc", "Artist - Title.lrc", or "Title.lrc"
                if filename == normTitle ||
                   filename.contains(normTitle) && (normArtist.isEmpty || filename.contains(normArtist)) {
                    if let content = try? String(contentsOf: fileURL, encoding: .utf8),
                       !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        return .synced(content)
                    }
                }
            }
        }

        return .notFound
    }
}
