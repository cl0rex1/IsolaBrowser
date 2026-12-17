import LocalAuthentication
import SwiftUI
import UIKit

/// Blocks third-party keyboards inside the browser: a custom keyboard with "full access"
/// can log every password and message typed into web pages.
final class IsolaAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        shouldAllowExtensionPointIdentifier extensionPointIdentifier: UIApplication.ExtensionPointIdentifier
    ) -> Bool {
        guard extensionPointIdentifier == .keyboard else { return true }
        let block = UserDefaults.standard.object(forKey: "isola.blockThirdPartyKeyboards") as? Bool ?? true
        return !block
    }
}

@main
struct IsolaBrowserApp: App {
    @UIApplicationDelegateAdaptor(IsolaAppDelegate.self) private var appDelegate
    @StateObject private var tabManager = TabManager()
    @Environment(\.scenePhase) private var scenePhase
    @State private var showPrivacyShield = false
    @State private var isLocked = UserDefaults.standard.bool(forKey: "isola.appLock")
    @State private var wasBackgrounded = true
    @State private var isAuthenticating = false

    var body: some Scene {
        WindowGroup {
            ZStack {
                BrowserRootView(tabManager: tabManager)

                if showPrivacyShield && tabManager.settings.privacyShieldInSwitcher && !isLocked {
                    PrivacyShieldView()
                        .transition(.opacity)
                        .zIndex(999)
                }

                if isLocked {
                    AppLockView(onUnlock: authenticate)
                        .transition(.opacity)
                        .zIndex(1000)
                }
            }
            .animation(.easeOut(duration: 0.2), value: isLocked)
            .onAppear {
                if isLocked { authenticate() }
            }
            .onChange(of: scenePhase) { newPhase in
                switch newPhase {
                case .active:
                    withAnimation(.easeOut(duration: 0.15)) {
                        showPrivacyShield = false
                    }
                    // Prompt automatically only after a real trip to the background,
                    // otherwise cancelling Face ID would re-trigger it in a loop.
                    if isLocked && wasBackgrounded {
                        authenticate()
                    }
                    wasBackgrounded = false
                case .inactive:
                    if tabManager.settings.privacyShieldInSwitcher {
                        showPrivacyShield = true
                    }
                case .background:
                    wasBackgrounded = true
                    if tabManager.settings.privacyShieldInSwitcher {
                        showPrivacyShield = true
                    }
                    if tabManager.settings.appLockEnabled {
                        isLocked = true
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

    private func authenticate() {
        guard isLocked, !isAuthenticating else { return }
        let context = LAContext()
        var error: NSError?
        // No passcode on the device: nothing to check against, don't lock the user out.
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            isLocked = false
            return
        }
        isAuthenticating = true
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Разблокировать Isola") { success, _ in
            DispatchQueue.main.async {
                isAuthenticating = false
                if success {
                    isLocked = false
                    Haptics.success()
                }
            }
        }
    }
}

/// Opaque lock screen shown until Face ID / Touch ID / passcode succeeds.
private struct AppLockView: View {
    let onUnlock: () -> Void

    var body: some View {
        ZStack {
            AuroraBackground(color: Color(red: 0.35, green: 0.78, blue: 0.98))

            VStack(spacing: 18) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 40, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 92, height: 92)
                    .glassSurface(in: RoundedRectangle(cornerRadius: 28, style: .continuous))

                Text("Isola заблокирована")
                    .font(.title3.weight(.bold))

                Button {
                    Haptics.tap()
                    onUnlock()
                } label: {
                    Label("Разблокировать", systemImage: "faceid")
                        .font(.headline)
                        .padding(.horizontal, 22)
                        .frame(height: 50)
                        .glassSurface(in: Capsule(), interactive: true)
                }
                .buttonStyle(PressScaleStyle(scale: 0.94))
            }
        }
    }
}
