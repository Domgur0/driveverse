import SwiftUI

/// Troubleshooting view: what the last lookup used, and per-provider attempts
/// with outcome, error detail and duration.
struct LyricsDiagnosticsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.locale) private var locale

    var body: some View {
        Form {
            Section {
                if let state = model.nowPlaying {
                    LabeledContent("Title") {
                        Text(state.title)
                    }
                    LabeledContent("Artist") {
                        Text(state.artist)
                    }
                } else {
                    Text("Nothing playing")
                        .foregroundStyle(.secondary)
                }
                LabeledContent("Source") {
                    Text(model.activeLyricsSourceDescription ?? "—")
                }
                LabeledContent("Status") {
                    Text(statusText)
                }
                if !model.attemptedLyricsProviders.isEmpty {
                    Text("Tried: \(model.attemptedLyricsProviders.map(\.shortName).joined(separator: " → "))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Current track")
            }

            Section {
                if model.lyricsDiagnostics.isEmpty {
                    Text("No attempts recorded yet.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(model.lyricsDiagnostics.reversed())) { attempt in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(attempt.provider.shortName)
                                    .font(.headline)
                                Spacer()
                                Text(outcomeText(attempt.outcome))
                                    .font(.caption.bold())
                                    .foregroundStyle(outcomeColor(attempt.outcome))
                            }
                            Text("\(attempt.title) — \(attempt.artist)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            if let detail = attempt.detail, !detail.isEmpty {
                                Text(detail)
                                    .font(.caption)
                                    .foregroundStyle(.red)
                            }
                            Text("\(attempt.durationMs) ms")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
                Button("Clear diagnostics", role: .destructive) {
                    model.clearLyricsDiagnostics()
                }
                .disabled(model.lyricsDiagnostics.isEmpty)
            } header: {
                Text("Provider attempts")
            }
        }
        .scrollContentBackground(.hidden)
        .background { NightBackground() }
        .navigationTitle("Lyrics diagnostics")
#if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
    }

    private var statusText: String {
        switch model.lyricsState {
        case .idle: return String(localized: "Idle", locale: locale)
        case .loading: return String(localized: "Loading…", locale: locale)
        case .synced: return String(localized: "Found", locale: locale)
        case .plain: return String(localized: "Found (not synced)", locale: locale)
        case .instrumental: return String(localized: "Instrumental", locale: locale)
        case .notFound: return String(localized: "Not found", locale: locale)
        case .failed: return String(localized: "Failed", locale: locale)
        }
    }

    private func outcomeText(_ outcome: LyricsProviderAttempt.Outcome) -> String {
        switch outcome {
        case .found: return String(localized: "Found", locale: locale)
        case .notFound: return String(localized: "Not found", locale: locale)
        case .failed: return String(localized: "Failed", locale: locale)
        }
    }

    private func outcomeColor(_ outcome: LyricsProviderAttempt.Outcome) -> Color {
        switch outcome {
        case .found: return .green
        case .notFound: return .secondary
        case .failed: return .red
        }
    }
}
