import SwiftUI
import UniformTypeIdentifiers

/// Secondary settings page: lyric source order, enabled state, parallel
/// racing, source credentials and diagnostics.
struct LyricsProvidersView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.locale) private var locale
    @State private var providerOrder: [LyricsProvider] = LyricsProviderSettings.loadPriority()
    @State private var providerEnabledMap: [LyricsProvider: Bool] = LyricsProviderSettings.loadEnabledMap()
    @State private var isParallelSearch: Bool = LyricsProviderSettings.isParallelSearchEnabled()
    @State private var spotifyWebCookie = SpotifyWebCookieStore().load() ?? ""
    @State private var isVerifyingToken = false
    @State private var tokenStatus: (message: String, isSuccess: Bool)?
    @State private var spicyKey = SpicyLyricsKeyStore().load() ?? ""

    var body: some View {
        Form {
            Section {
                ForEach(Array(providerOrder.enumerated()), id: \.element.id) { index, provider in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("\(index + 1).")
                                .font(.headline)
                                .foregroundStyle(.secondary)
                                .frame(width: 24, alignment: .leading)
                            Text(LocalizedStringKey(provider.displayName))
                                .font(.headline)
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { providerEnabledMap[provider] ?? true },
                                set: { newValue in
                                    providerEnabledMap[provider] = newValue
                                    LyricsProviderSettings.saveEnabledMap(providerEnabledMap)
                                    model.clearLyricsCache()
                                    model.retryLyrics()
                                }
                            ))
                            .labelsHidden()

                            Button {
                                moveProvider(from: index, to: index - 1)
                            } label: {
                                Image(systemName: "arrow.up.circle")
                                    .imageScale(.large)
                            }
                            .buttonStyle(.plain)
                            .disabled(index == 0)

                            Button {
                                moveProvider(from: index, to: index + 1)
                            } label: {
                                Image(systemName: "arrow.down.circle")
                                    .imageScale(.large)
                            }
                            .buttonStyle(.plain)
                            .disabled(index == providerOrder.count - 1)
                        }

                        Text(LocalizedStringKey(provider.statusDescription))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
                .onMove(perform: moveProviders)

                Toggle("Parallel Racing (Fastest & Best Synced)", isOn: Binding(
                    get: { isParallelSearch },
                    set: { newValue in
                        isParallelSearch = newValue
                        LyricsProviderSettings.setParallelSearchEnabled(newValue)
                        model.clearLyricsCache()
                        model.retryLyrics()
                    }
                ))

                Button("Reset Provider Priority to Default") {
                    providerOrder = LyricsProvider.defaultPriority
                    LyricsProviderSettings.savePriority(providerOrder)
                    providerEnabledMap = Dictionary(uniqueKeysWithValues: LyricsProvider.allCases.map { ($0, true) })
                    LyricsProviderSettings.saveEnabledMap(providerEnabledMap)
                    model.clearLyricsCache()
                    model.retryLyrics()
                }

                NavigationLink("Lyrics diagnostics") {
                    LyricsDiagnosticsView()
                }
            } header: {
                Text("Lyrics Providers")
            } footer: {
                Text("Providers are listed in search order. Tap Edit to drag-reorder, or use the arrow buttons. When Parallel Racing is on, all enabled network providers are queried together — the highest-priority provider that returns synced lyrics wins, and rate-limited sources are only used as a fallback. When it is off, providers are queried one at a time in this order.")
            }

            Section {
                SecureField("Spotify Web Token (Bearer BQ...) or sp_dc", text: $spotifyWebCookie)
#if os(iOS)
                    .textInputAutocapitalization(.never)
#endif
                    .autocorrectionDisabled()
                HStack {
                    Button(isVerifyingToken ? "Verifying…" : "Save & Verify Token") {
                        let clean = spotifyWebCookie.trimmingCharacters(in: .whitespacesAndNewlines)
                        SpotifyWebCookieStore().save(clean)
                        model.clearLyricsCache()
                        model.retryLyrics()

                        isVerifyingToken = true
                        Task {
                            let result = await SpotifyColorLyricsClient().verifyToken(input: clean)
                            await MainActor.run {
                                isVerifyingToken = false
                                switch result {
                                case .valid(let name):
                                    tokenStatus = (String(localized: "Token valid — signed in as \(name).", locale: locale), true)
                                case .expired:
                                    tokenStatus = (String(localized: "Token expired — Spotify Web tokens last about an hour. Grab a fresh one from open.spotify.com DevTools.", locale: locale), false)
                                case .invalid:
                                    tokenStatus = (String(localized: "Token invalid or not accepted. If you pasted sp_dc, a Web Player bearer token may be required.", locale: locale), false)
                                case .networkError:
                                    tokenStatus = (String(localized: "Network error while verifying the token.", locale: locale), false)
                                }
                            }
                        }
                    }
                    .disabled(spotifyWebCookie.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isVerifyingToken)

                    if isVerifyingToken {
                        Spacer()
                        ProgressView()
                    }
                }

                if let tokenStatus {
                    Label(tokenStatus.message, systemImage: tokenStatus.isSuccess ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(tokenStatus.isSuccess ? .green : .red)
                        .font(.footnote)
                }

                Button("Delete Spotify lyrics credentials", role: .destructive) {
                    SpotifyWebCookieStore().clear()
                    spotifyWebCookie = ""
                    tokenStatus = nil
                    model.clearLyricsCache()
                    model.retryLyrics()
                }
                .disabled(spotifyWebCookie.isEmpty)
            } header: {
                Text("Spotify Web Player (Lyrics)")
            } footer: {
                Text("Optional. Paste a Spotify Web Player bearer token (starts with BQ…) or an sp_dc cookie to read Spotify's own synced lyrics. Bearer tokens expire after about an hour. Save & Verify checks the token before it is used.")
            }

            Section {
                SecureField("Spicy Lyrics client key (sl_pk…)", text: $spicyKey)
#if os(iOS)
                    .textInputAutocapitalization(.never)
#endif
                    .autocorrectionDisabled()
                HStack {
                    Button("Save key") {
                        let clean = spicyKey.trimmingCharacters(in: .whitespacesAndNewlines)
                        SpicyLyricsKeyStore().save(clean)
                        model.clearLyricsCache()
                        model.retryLyrics()
                    }
                    .disabled(spicyKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .buttonStyle(.borderless)

                    Spacer()

                    if !spicyKey.isEmpty {
                        Button("Delete key", role: .destructive) {
                            SpicyLyricsKeyStore().clear()
                            spicyKey = ""
                            model.clearLyricsCache()
                            model.retryLyrics()
                        }
                        .buttonStyle(.borderless)
                    }
                }
            } header: {
                Text("Spicy Lyrics (Optional)")
            } footer: {
                Text("Spicy Lyrics needs your own client key (starts with sl_pk…), created at developers.spicylyrics.org. Without a key the provider is skipped.")
            }
        }
        .scrollContentBackground(.hidden)
        .background { NightBackground() }
        .navigationTitle("Lyrics Providers")
#if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                EditButton()
            }
        }
#endif
    }

    private func moveProvider(from sourceIndex: Int, to destinationIndex: Int) {
        guard providerOrder.indices.contains(sourceIndex),
              providerOrder.indices.contains(destinationIndex) else { return }
        providerOrder.swapAt(sourceIndex, destinationIndex)
        LyricsProviderSettings.savePriority(providerOrder)
        model.clearLyricsCache()
        model.retryLyrics()
    }

    /// Drag-and-drop reorder from the Edit mode of the providers list.
    private func moveProviders(from source: IndexSet, to destination: Int) {
        providerOrder.move(fromOffsets: source, toOffset: destination)
        LyricsProviderSettings.savePriority(providerOrder)
        model.clearLyricsCache()
        model.retryLyrics()
    }
}
