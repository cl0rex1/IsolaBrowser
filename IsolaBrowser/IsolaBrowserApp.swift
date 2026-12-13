import SwiftUI

@main
struct IsolaBrowserApp: App {
    @StateObject private var tabManager = TabManager()
    @Environment(\.scenePhase) private var scenePhase
    @State private var showPrivacyShield = false

    var body: some Scene {
        WindowGroup {
            ZStack {
                BrowserRootView(tabManager: tabManager)

                if showPrivacyShield && tabManager.settings.privacyShieldInSwitcher {
                    PrivacyShieldView()
                        .transition(.opacity)
                        .zIndex(999)
                }
            }
            .onChange(of: scenePhase) { newPhase in
                switch newPhase {
                case .active:
                    withAnimation(.easeOut(duration: 0.15)) {
                        showPrivacyShield = false
                    }
                case .inactive:
                    if tabManager.settings.privacyShieldInSwitcher {
                        showPrivacyShield = true
                    }
                case .background:
                    if tabManager.settings.privacyShieldInSwitcher {
                        showPrivacyShield = true
                    }
                    if tabManager.settings.autoBurnOnBackground {
                        tabManager.burnAllTabs(silent: true)
                    }
                @unknown default:
                    break
                }
            }
        }
    }
}
