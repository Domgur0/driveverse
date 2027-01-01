import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.locale) private var locale
    @AppStorage(AppModel.pollIntervalKey) private var pollInterval: Double = 5
    @AppStorage(AppLanguage.storageKey) private var appLanguage: AppLanguage = .system
    @State private var cacheCleared = false
    @State private var cacheResetTask: Task<Void, Never>?
    @AppStorage(LyricOffset.storageKey) private var lyricOffsetMs: Int = 0
    @AppStorage(AppModel.showTranslationKey) private var showTranslation: Bool = true
    @AppStorage(AppModel.showRomanizationKey) private var showRomanization: Bool = false
    @AppStorage(AppModel.pipLyricsEnabledKey) private var pipLyricsEnabled: Bool = false
    @AppStorage(AppModel.pipSingleLineKey) private var pipSingleLine: Bool = false
    @State private var spotifyClientID = ""
    @State private var didLoadSpotifyClientID = false
    @State private var spotifyMessage: (text: String, isSuccess: Bool)?
    @State private var isConnectingSpotify = false
    @State private var exportDocument: SettingsBackupDocument?
    @State private var isExporting = false
    @State private var isImportingBackup = false
    @State private var backupMessage: (text: String, isSuccess: Bool)?

    var body: some View {
        Form {
            Section {
                Picker("Language", selection: $appLanguage) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(language.displayName).tag(language)
                    }
                }
            } header: {
                Text("Language")
            } footer: {
                Text("Applies to the DriveVerse interface. System permission prompts and Siri shortcuts follow the system language.")
            }

            Section {
                Picker("Preferred source", selection: pinBinding) {
                    ForEach(SourcePin.allCases) { pin in
                        Text(LocalizedStringKey(pin.displayName)).tag(pin)
                    }
                }
            } header: {
                Text("Source")
            } footer: {
                Text("Automatic prefers Apple Music whenever it's playing (local, exact position), otherwise Spotify. Pin a source to ignore the other.")
            }

            Section {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Lyric timing offset")
                        Spacer()
                        Text(offsetLabel)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Slider(
                        value: Binding(
                            get: { Double(lyricOffsetMs) },
                            set: { newValue in
                                let ms = LyricOffset.normalize(Int(newValue.rounded()))
                                lyricOffsetMs = ms
                                model.setLyricOffset(ms)
                            }
                        ),
                        in: Double(LyricOffset.minMs)...Double(LyricOffset.maxMs),
                        step: Double(LyricOffset.stepMs)
                    )
                    Button("Reset offset") {
                        lyricOffsetMs = 0
                        model.setLyricOffset(0)
                    }
                    .font(.footnote)
                }
                Toggle("Show lyric translation", isOn: Binding(
                    get: { showTranslation },
                    set: { newValue in
                        showTranslation = newValue
                        model.setShowTranslation(newValue)
                    }
                ))
                Toggle("Show lyric romanization", isOn: Binding(
                    get: { showRomanization },
                    set: { newValue in
                        showRomanization = newValue
                        model.setShowRomanization(newValue)
                    }
                ))
                Toggle("Floating lyrics (Picture in Picture)", isOn: Binding(
                    get: { pipLyricsEnabled },
                    set: { newValue in
                        pipLyricsEnabled = newValue
                        model.setPiPLyricsEnabled(newValue)
                    }
                ))
                Toggle("Single-line floating lyrics", isOn: Binding(
                    get: { pipSingleLine },
                    set: { newValue in
                        pipSingleLine = newValue
                        model.setPiPSingleLine(newValue)
                    }
                ))
            } header: {
                Text("Lyrics playback")
            } footer: {
                Text("Positive offset makes lyrics appear earlier, negative later — handy when a source's timing drifts or the device adds delay. Translations appear as a secondary line when the provider returns one. Floating lyrics shows the current line and its translation in a Picture-in-Picture window over other apps; closing that window turns it off. It uses the audio background mode to keep running. Single-line floating lyrics shows only the current line.")
            }

            Section {
                NavigationLink {
                    LyricsProvidersView()
                } label: {
                    Label("Lyrics Providers", systemImage: "text.quote")
                }
                Button("Clear lyrics cache") {
                    model.clearLyricsCache()
                    cacheCleared = true
                    cacheResetTask?.cancel()
                    cacheResetTask = Task {
                        try? await Task.sleep(for: .seconds(2))
                        guard !Task.isCancelled else { return }
                        cacheCleared = false
                    }
                }
                if cacheCleared {
                    Label("Cache cleared", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
            } header: {
                Text("Lyrics")
            } footer: {
                Text("Lyric sources, their order, parallel racing, credentials and diagnostics are inside Lyrics Providers. Lyrics are fetched from the enabled providers and cached on this device for at most 30 days.")
            }

            Section {
                VStack(alignment: .leading) {
                    HStack {
                        Text("Poll interval")
                        Spacer()
                        Text("\(Int(pollInterval)) s")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Slider(value: $pollInterval, in: 3...10, step: 1)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Group {
                        if model.spotifyHasSavedClientID,
                           let id = model.spotifyClientID, !id.isEmpty {
                            Label("Saved Client ID: \(maskedClientID(id))", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        } else if model.spotifyHasClientID {
                            Label("Using the built-in Client ID", systemImage: "checkmark.circle")
                                .foregroundStyle(.secondary)
                        } else {
                            Label("No Client ID saved", systemImage: "exclamationmark.circle")
                                .foregroundStyle(.secondary)
                        }
                    }
                    .font(.caption)
                    Text("Spotify Client ID")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("Client ID from developer.spotify.com", text: $spotifyClientID)
#if os(iOS)
                        .textInputAutocapitalization(.never)
#endif
                        .autocorrectionDisabled()
                        .font(.body.monospaced())
                    HStack {
                        Button("Save Client ID") {
                            let clean = spotifyClientID.trimmingCharacters(in: .whitespacesAndNewlines)
                            if model.updateSpotifyClientID(clean) {
                                spotifyClientID = clean
                                spotifyMessage = (String(localized: "Client ID saved on this device.", locale: locale), true)
                            } else {
                                spotifyMessage = (String(localized: "Couldn't save Client ID. Try again.", locale: locale), false)
                            }
                        }
                        .disabled(spotifyClientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .buttonStyle(.borderless)

                        Spacer()
                    }
                    if let spotifyMessage {
                        Label(spotifyMessage.text, systemImage: spotifyMessage.isSuccess ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(spotifyMessage.isSuccess ? .green : .red)
                            .font(.footnote)
                    }
                    if model.spotifyConnected {
                        Label("Spotify connected.", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                            .font(.footnote)
                    } else if model.spotifyNeedsReconnect {
                        Text("Session expired")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
#if os(iOS)
                    if model.spotifyHasClientID && !model.spotifyConnected {
                        Button(isConnectingSpotify ? "Connecting…" : "Connect Spotify") {
                            isConnectingSpotify = true
                            spotifyMessage = nil
                            Task {
                                let ok = await model.connectSpotify()
                                await MainActor.run {
                                    isConnectingSpotify = false
                                    if ok {
                                        spotifyMessage = (String(localized: "Spotify connected.", locale: locale), true)
                                    } else {
                                        let message = model.errorMessage
                                            ?? String(localized: "Spotify connection failed. Try again.", locale: locale)
                                        spotifyMessage = (message, false)
                                    }
                                }
                            }
                        }
                        .disabled(isConnectingSpotify)
                    }
#endif
                }
                .padding(.vertical, 4)
                if !spotifyClientID.isEmpty {
                    Button("Clear", role: .destructive) {
                        spotifyClientID = ""
                        if model.updateSpotifyClientID("") {
                            spotifyMessage = (String(localized: "Client ID cleared.", locale: locale), true)
                        } else {
                            spotifyMessage = (String(localized: "Couldn't clear Client ID. Try again.", locale: locale), false)
                        }
                    }
                    .buttonStyle(.borderless)
                }
                if model.spotifyConnected {
                    Button("Disconnect Spotify", role: .destructive) {
                        model.disconnectSpotify()
                    }
                }
            } header: {
                Text("Spotify")
            } footer: {
                Text("How often DriveVerse asks Spotify what's playing. Lower is snappier; higher saves battery and API quota. Between reports, lyric timing is extrapolated locally. Paste the Client ID from your app at developer.spotify.com/dashboard and add driveverse://callback as a Redirect URI — no client secret is needed. The ID is stored on this device. Saving the ID only enables the Connect button: you must tap Connect Spotify and finish the login before Spotify playback and lyrics can be read.")
            }

            Section {
                NavigationLink("Start automatically with CarPlay") {
                    DriveModeGuideView()
                }
            } header: {
                Text("Drive Mode & battery")
            } footer: {
                Text("Drive Mode keeps DriveVerse awake in the background using a low-power location session, so lyrics keep updating on CarPlay and the lock screen while you drive. Locations are discarded immediately and never stored. It uses extra battery, so it's opt-in. This approach is fine for a personal sideloaded app but would not pass App Store review.")
            }

            Section {
                LabeledContent("Version") {
                    Text(versionString)
                        .foregroundStyle(.secondary)
                }
                Link("Lyrics by LRCLIB", destination: URL(string: "https://lrclib.net")!)
                Link("Source on GitHub", destination: URL(string: "https://github.com/praveetgupta/driveverse")!)
            } header: {
                Text("About")
            } footer: {
                Text("DriveVerse is a personal-use app. Lyrics are fetched from third-party sources for private, non-commercial display. Do not distribute this app without licensed lyrics providers.")
            }

            Section {
                Button("Export settings") {
                    if let data = SettingsBackup.export(overrides: model.lyricsOverrides()) {
                        exportDocument = SettingsBackupDocument(text: String(decoding: data, as: UTF8.self))
                        isExporting = true
                    }
                }
                Button("Import settings") {
                    isImportingBackup = true
                }
                if let backupMessage {
                    Label(backupMessage.text, systemImage: backupMessage.isSuccess ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(backupMessage.isSuccess ? .green : .red)
                        .font(.footnote)
                }
            } header: {
                Text("Backup")
            } footer: {
                Text("Exports lyric source order and switches, language, timing offset, translation setting and manual lyric overrides. Credentials (Spotify login, sp_dc token) are never exported.")
            }
        }
        .scrollContentBackground(.hidden)
        .background { NightBackground() }
        .navigationTitle("Settings")
        .fileExporter(
            isPresented: $isExporting,
            document: exportDocument,
            contentType: .json,
            defaultFilename: SettingsBackup.defaultFilename
        ) { result in
            if case .failure(let error) = result {
                backupMessage = (error.localizedDescription, false)
            }
        }
        .fileImporter(isPresented: $isImportingBackup, allowedContentTypes: [.json]) { result in
            handleImportBackup(result)
        }
        .onAppear {
            guard !didLoadSpotifyClientID else { return }
            didLoadSpotifyClientID = true
            spotifyClientID = model.spotifyHasSavedClientID ? (model.spotifyClientID ?? "") : ""
        }
#if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
    }

    private var versionString: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(version) (\(build))"
    }

    private var pinBinding: Binding<SourcePin> {
        Binding(get: { model.sourcePin }, set: { model.sourcePin = $0 })
    }

    private var offsetLabel: String {
        String(format: "%+.2f s", Double(lyricOffsetMs) / 1000)
    }

    private func maskedClientID(_ id: String) -> String {
        id.count > 4 ? "••••" + id.suffix(4) : "••••"
    }

    private func handleImportBackup(_ result: Result<URL, Error>) {
        switch result {
        case .failure(let error):
            backupMessage = (error.localizedDescription, false)
        case .success(let url):
            let scoped = url.startAccessingSecurityScopedResource()
            defer {
                if scoped { url.stopAccessingSecurityScopedResource() }
            }
            guard let data = try? Data(contentsOf: url) else {
                backupMessage = (String(localized: "Couldn't read the backup file.", locale: locale), false)
                return
            }
            let ok = SettingsBackup.importBackup(data, overrideStore: LyricsOverrideStore())
            if ok {
                lyricOffsetMs = LyricOffset.stored
                showTranslation = UserDefaults.standard.object(forKey: AppModel.showTranslationKey) as? Bool ?? true
                model.reloadSettingsAfterImport()
                backupMessage = (String(localized: "Settings imported.", locale: locale), true)
            } else {
                backupMessage = (String(localized: "This backup file isn't valid.", locale: locale), false)
            }
        }
    }

}
