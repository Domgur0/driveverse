import SwiftUI
import UniformTypeIdentifiers

/// Manual lyric correction: search every enabled provider for the current
/// track, or import a local `.lrc` file. The chosen result is stored as a
/// per-track override that wins over cache and automatic lookups.
struct ManualLyricsSearchView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    @State private var title = ""
    @State private var artist = ""
    @State private var didPrefill = false
    @State private var candidates: [LyricsCandidate] = []
    @State private var isSearching = false
    @State private var didSearch = false
    @State private var isImporting = false
    @State private var importError: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Title", text: $title)
                    TextField("Artist", text: $artist)
                    Button {
                        search()
                    } label: {
                        HStack {
                            Text("Search")
                            if isSearching {
                                Spacer()
                                ProgressView()
                            }
                        }
                    }
                    .disabled(isSearching || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } header: {
                    Text("Search lyrics")
                }

                Section {
                    if isSearching && candidates.isEmpty {
                        ProgressView()
                    } else if didSearch && candidates.isEmpty {
                        Text("No results from any enabled provider.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(candidates) { candidate in
                            Button {
                                model.applyLyricsOverride(candidate.result, providerName: candidate.provider.badgeName)
                                dismiss()
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(LocalizedStringKey(candidate.provider.displayName))
                                        .font(.caption.bold())
                                        .foregroundStyle(.secondary)
                                    Text(candidate.preview)
                                        .font(.subheadline)
                                        .lineLimit(2)
                                        .foregroundStyle(.primary)
                                }
                            }
                        }
                    }
                } header: {
                    Text("Results")
                }

                Section {
                    Button {
                        isImporting = true
                    } label: {
                        Label("Import .lrc file", systemImage: "doc.badge.plus")
                    }
                    if model.hasLyricsOverride {
                        Button("Restore automatic lyrics", role: .destructive) {
                            model.clearLyricsOverride()
                            dismiss()
                        }
                    }
                } footer: {
                    if let importError {
                        Text(importError)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Manual lyrics")
#if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .fileImporter(isPresented: $isImporting, allowedContentTypes: Self.lrcTypes) { result in
                handleImport(result)
            }
            .task {
                if !didPrefill {
                    didPrefill = true
                    if let state = model.nowPlaying {
                        title = state.title
                        artist = state.artist
                    }
                }
                if !title.isEmpty {
                    search()
                }
            }
        }
    }

    private static var lrcTypes: [UTType] {
        var types: [UTType] = []
        if let lrc = UTType(filenameExtension: "lrc") {
            types.append(lrc)
        }
        types.append(.plainText)
        return types
    }

    private func search() {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedArtist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { return }
        isSearching = true
        didSearch = false
        candidates = []
        Task {
            let results = await model.searchLyricsCandidates(title: trimmedTitle, artist: trimmedArtist)
            await MainActor.run {
                candidates = results
                isSearching = false
                didSearch = true
            }
        }
    }

    private func handleImport(_ result: Result<URL, Error>) {
        switch result {
        case .failure(let error):
            importError = error.localizedDescription
        case .success(let url):
            let scoped = url.startAccessingSecurityScopedResource()
            defer {
                if scoped { url.stopAccessingSecurityScopedResource() }
            }
            do {
                let text = try String(contentsOf: url, encoding: .utf8)
                guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    importError = String(localized: "The file is empty.", locale: locale)
                    return
                }
                let fetchResult: LyricsFetchResult = LRCParser.parse(text).isEmpty
                    ? .plain(text)
                    : .synced(SyncedLyrics(lrc: text, translation: nil))
                model.applyLyricsOverride(
                    fetchResult,
                    providerName: String(localized: "Imported .lrc", locale: locale)
                )
                dismiss()
            } catch {
                importError = error.localizedDescription
            }
        }
    }
}
