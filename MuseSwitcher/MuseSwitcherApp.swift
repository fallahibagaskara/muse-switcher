import SwiftUI

@main
struct MuseSwitcherApp: App {
    @StateObject private var store = AccountStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .onChange(of: scenePhase) { _, newPhase in
                    if newPhase == .background {
                        // Persist every account's live cookies before the
                        // app is suspended, so logins survive a relaunch.
                        WebViewManager.shared.saveAllCookies(into: store)
                    }
                }
        }
    }
}
