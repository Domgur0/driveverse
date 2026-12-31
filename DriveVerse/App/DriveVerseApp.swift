#if os(iOS)
import SwiftUI

@main
struct DriveVerseApp: App {
    private let model = AppModel.shared
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(AppLanguage.storageKey) private var appLanguage: AppLanguage = .system

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environmentObject(model)
                // Text(LocalizedStringKey) resolves against this locale, so
                // the Settings → Language picker re-renders the UI in place.
                .environment(\.locale, appLanguage.locale)
                // Night Drive is a dark-only UI — the palette assumes it.
                .preferredColorScheme(.dark)
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { model.foregroundResync() }
                }
        }
    }
}
#endif
