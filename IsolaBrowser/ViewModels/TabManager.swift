import Combine
import Foundation
import SwiftUI
import UIKit
import WebKit

/// Orchestrates all open browser tabs, ensuring EVERY tab receives a unique,
/// non-persistent incognito container and is thoroughly wiped when closed.
@MainActor
final class TabManager: ObservableObject {
    @Published private(set) var tabs: [BrowserTab] = []
    @Published var activeTabID: UUID?
    @Published var activeDialog: WebDialogRequest?
    @Published var burnToastMessage: String?

    let settings: PrivacySettings
    let trackerBlocker: TrackerBlocker
    let translator: PageTranslator

    private var colorCounter: Int = 0
    private var toastDismissTask: Task<Void, Never>?

    var activeTab: BrowserTab? {
        guard let activeTabID else { return tabs.first }
        return tabs.first(where: { $0.id == activeTabID }) ?? tabs.first
    }

    init(settings: PrivacySettings? = nil, trackerBlocker: TrackerBlocker? = nil) {
        let resolvedSettings = settings ?? PrivacySettings()
        let resolvedBlocker = trackerBlocker ?? TrackerBlocker()
        self.settings = resolvedSettings
        self.trackerBlocker = resolvedBlocker
        self.translator = PageTranslator(settings: resolvedSettings)

        // Always start with one clean, isolated tab.
        let initial = createIsolatedTab(activate: true)
        self.activeTabID = initial.id
        translator.onNotice = { [weak self] message in
            self?.showToast(message)
        }

        // Compile content blocker rules in background and apply to open tabs once ready.
        Task {
            let ruleList = await resolvedBlocker.compileIfNeeded()
            if let ruleList, resolvedSettings.trackerBlockerEnabled || resolvedSettings.turboSpeedModeEnabled {
                for tab in self.tabs {
                    tab.applyContentRuleList(ruleList, enabled: true)
                }
            }
        }
    }

    /// Creates a brand-new tab with an ABSOLUTELY NEW `WKWebsiteDataStore.nonPersistent()` profile.
    @discardableResult
    func createIsolatedTab(url: URL? = nil, activate: Bool = true) -> BrowserTab {
        if activate {
            activeTab?.captureSnapshot()
            if settings.turboSpeedModeEnabled {
                activeTab?.setMediaSuspended(true)
            }
        }

        let seed = colorCounter
        colorCounter += 1

        let tab = BrowserTab(
            settings: settings,
            contentRuleList: trackerBlocker.compiledRuleList,
            colorSeed: seed
        )

        tab.onRequestNewIsolatedTab = { [weak self] targetURL in
            Task { @MainActor [weak self] in
                self?.createIsolatedTab(url: targetURL, activate: true)
            }
        }

        tab.translator = translator
        tab.onToast = { [weak self] message in
            self?.showToast(message)
        }

        tab.onJavaScriptDialog = { [weak self] dialog in
            Task { @MainActor [weak self] in
                self?.activeDialog = dialog
            }
        }

        tabs.append(tab)

        if let url {
            tab.load(url: url)
        }

        if activate {
            activeTabID = tab.id
            tab.setMediaSuspended(false)
        }

        return tab
    }

    /// Opens the currently loaded page URL inside a BRAND NEW isolated tab with a clean profile.
    func openCurrentPageInNewIsolatedTab() {
        guard let current = activeTab, !current.isShowingStartPage else { return }
        if current.isShowingIsolationTest {
            let newTab = createIsolatedTab(activate: true)
            newTab.loadIsolationTestPage()
            let generator = UIImpactFeedbackGenerator(style: .medium)
            generator.impactOccurred()
            showToast("Страница открыта в новом профиле \(newTab.profile.shortCode)")
        } else if let url = current.currentURL {
            let newTab = createIsolatedTab(url: url, activate: true)
            let generator = UIImpactFeedbackGenerator(style: .medium)
            generator.impactOccurred()
            showToast("Страница открыта в новом профиле \(newTab.profile.shortCode)")
        }
    }

    func selectTab(_ id: UUID) {
        guard id != activeTabID, tabs.contains(where: { $0.id == id }) else { return }
        activeTab?.captureSnapshot()
        if settings.turboSpeedModeEnabled {
            activeTab?.setMediaSuspended(true)
        }
        activeTabID = id
        activeTab?.setMediaSuspended(false)
    }

    /// Closes a tab and permanently destroys its isolated WebKit data store and WebView.
    func closeTab(_ id: UUID) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        let removed = tabs.remove(at: index)
        removed.destroy()

        if tabs.isEmpty {
            let fresh = createIsolatedTab(activate: true)
            activeTabID = fresh.id
        } else if activeTabID == id {
            let nextIndex = min(index, tabs.count - 1)
            activeTabID = tabs[nextIndex].id
        }
    }

    /// Instantly destroys EVERY open tab and all ephemeral profiles, then starts a single clean tab.
    func burnAllTabs(silent: Bool = false) {
        TranslationCache.shared.clear()
        let oldTabs = tabs
        tabs.removeAll()
        activeTabID = nil

        for tab in oldTabs {
            tab.destroy()
        }

        let fresh = createIsolatedTab(activate: true)
        activeTabID = fresh.id

        if !silent {
            let generator = UINotificationFeedbackGenerator()
            generator.notificationOccurred(.success)
            showToast("Все профили уничтожены • Новый профиль \(fresh.profile.shortCode)")
        }
    }

    /// Replaces only the active tab's ephemeral container with a brand-new profile and reloads its URL.
    func resetActiveTabProfile() async {
        guard let tab = activeTab else { return }
        await tab.resetProfile(contentRuleList: trackerBlocker.compiledRuleList)
        let generator = UIImpactFeedbackGenerator(style: .medium)
        generator.impactOccurred()
        showToast("Новый чистый профиль \(tab.profile.shortCode)")
    }

    /// Applies updated privacy settings across all currently open tabs.
    func syncSettingsToAllTabs() {
        translator.resetEngineState()
        Task {
            let ruleList = await trackerBlocker.compileIfNeeded()
            let shouldBlock = settings.trackerBlockerEnabled || settings.turboSpeedModeEnabled
            for tab in tabs {
                tab.applyContentRuleList(ruleList, enabled: shouldBlock)
                tab.applyJavaScriptSetting(settings.javascriptEnabled)
                tab.applyOverlayBypassSetting(settings.antiOverlayBypassEnabled)
                tab.applyProxySettings()
                tab.applyPageSettings()
                if settings.turboSpeedModeEnabled && tab.id != activeTabID {
                    tab.setMediaSuspended(true)
                } else {
                    tab.setMediaSuspended(false)
                }
            }
        }
    }

    func navigateActiveTab(input: String) {
        guard let url = URLSanitizer.resolveInput(
            input,
            searchEngine: settings.searchEngine,
            stripTrackers: settings.stripTrackingParameters
        ) else { return }

        if let tab = activeTab {
            tab.load(url: url)
        } else {
            createIsolatedTab(url: url, activate: true)
        }
    }

    func showToast(_ message: String) {
        toastDismissTask?.cancel()
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            burnToastMessage = message
        }
        toastDismissTask = Task {
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(.easeOut(duration: 0.25)) {
                    self.burnToastMessage = nil
                }
            }
        }
    }
}
