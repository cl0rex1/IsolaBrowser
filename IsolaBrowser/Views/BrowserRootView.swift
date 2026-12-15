import SwiftUI

struct BrowserRootView: View {
    @ObservedObject var tabManager: TabManager

    @State private var addressText: String = ""
    @State private var isEditingAddress: Bool = false
    @FocusState private var addressFocus: Bool

    @State private var showTabSwitcher: Bool = false
    @State private var showProfileInspector: Bool = false
    @State private var showSettings: Bool = false
    @State private var showFindInPage: Bool = false
    @State private var findQuery: String = ""
    @State private var findMatchCount: Int = 0
    @State private var promptInputText: String = ""
    @State private var activeVideoStream: DetectedVideoStream?
    @AppStorage("isola.theme") private var themeRaw: String = AppTheme.system.rawValue

    var body: some View {
        ZStack(alignment: .top) {
            Color(.systemBackground)
                .ignoresSafeArea()

            if let tab = tabManager.activeTab {
                ActiveTabHostView(
                    tab: tab,
                    tabManager: tabManager,
                    addressText: $addressText,
                    isEditingAddress: $isEditingAddress,
                    addressFocus: $addressFocus,
                    showTabSwitcher: $showTabSwitcher,
                    showProfileInspector: $showProfileInspector,
                    showSettings: $showSettings,
                    showFindInPage: $showFindInPage,
                    findQuery: $findQuery,
                    findMatchCount: $findMatchCount,
                    onLaunchNativePlayer: { stream in
                        activeVideoStream = stream
                    }
                )
            }

            // Ephemeral toast banner (e.g. after Burn All or Profile Reset)
            if let toast = tabManager.burnToastMessage {
                HStack(spacing: 8) {
                    Image(systemName: "flame.fill")
                        .foregroundStyle(Color(red: 1.0, green: 0.45, blue: 0.35))
                    Text(toast)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(
                    Capsule().strokeBorder(Color.primary.opacity(0.15), lineWidth: 1)
                )
                .padding(.top, 12)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .preferredColorScheme((AppTheme(rawValue: themeRaw) ?? .system).colorScheme)
        .sheet(isPresented: $showTabSwitcher) {
            TabSwitcherView(tabManager: tabManager)
        }
        .sheet(isPresented: $showProfileInspector) {
            if let tab = tabManager.activeTab {
                ProfileInspectorSheet(
                    tab: tab,
                    onResetProfile: {
                        Task {
                            await tabManager.resetActiveTabProfile()
                        }
                    },
                    onOpenIsolationTest: {
                        tab.loadIsolationTestPage()
                    }
                )
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsSheet(
                settings: tabManager.settings,
                onSettingsChanged: {
                    tabManager.syncSettingsToAllTabs()
                }
            )
        }
        .fullScreenCover(item: $activeVideoStream) { stream in
            ZStack(alignment: .topTrailing) {
                NativeVideoPlayerSheet(stream: stream)
                    .ignoresSafeArea()

                Button {
                    activeVideoStream = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 30))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color.black.opacity(0.6))
                        .padding(16)
                }
            }
        }
        .alert(
            tabManager.activeDialog?.originHost ?? "Страница",
            isPresented: Binding(
                get: { tabManager.activeDialog != nil },
                set: { presented in
                    if !presented, let pending = tabManager.activeDialog {
                        dismissPendingDialogWithCancel(pending)
                    }
                }
            ),
            presenting: tabManager.activeDialog
        ) { dialog in
            switch dialog.kind {
            case .alert(_, let completion):
                Button("ОК") {
                    tabManager.activeDialog = nil
                    completion()
                }
            case .confirm(_, let completion):
                Button("Отмена", role: .cancel) {
                    tabManager.activeDialog = nil
                    completion(false)
                }
                Button("ОК") {
                    tabManager.activeDialog = nil
                    completion(true)
                }
            case .prompt(_, let defaultText, let completion):
                TextField(defaultText ?? "", text: $promptInputText)
                Button("Отмена", role: .cancel) {
                    tabManager.activeDialog = nil
                    completion(nil)
                }
                Button("ОК") {
                    let result = promptInputText
                    tabManager.activeDialog = nil
                    completion(result)
                }
            }
        } message: { dialog in
            switch dialog.kind {
            case .alert(let message, _),
                 .confirm(let message, _),
                 .prompt(let message, _, _):
                Text(message)
            }
        }
        .onChange(of: tabManager.activeDialog?.id) { _ in
            if case .prompt(_, let defaultText, _) = tabManager.activeDialog?.kind {
                promptInputText = defaultText ?? ""
            }
        }
    }

    private func dismissPendingDialogWithCancel(_ dialog: WebDialogRequest) {
        tabManager.activeDialog = nil
        switch dialog.kind {
        case .alert(_, let completion):
            completion()
        case .confirm(_, let completion):
            completion(false)
        case .prompt(_, _, let completion):
            completion(nil)
        }
    }
}

/// Observes the currently active `BrowserTab` directly so progress, URL, and webView swaps update smoothly.
private struct ActiveTabHostView: View {
    @ObservedObject var tab: BrowserTab
    @ObservedObject var tabManager: TabManager

    @Binding var addressText: String
    @Binding var isEditingAddress: Bool
    var addressFocus: FocusState<Bool>.Binding

    @Binding var showTabSwitcher: Bool
    @Binding var showProfileInspector: Bool
    @Binding var showSettings: Bool
    @Binding var showFindInPage: Bool
    @Binding var findQuery: String
    @Binding var findMatchCount: Int
    let onLaunchNativePlayer: (DetectedVideoStream) -> Void
    @AppStorage("isola.accent") private var accentRaw: String = AccentChoice.mono.rawValue

    private var accent: Color {
        (AccentChoice(rawValue: accentRaw) ?? .mono).color ?? tab.profile.accentColor
    }

    var body: some View {
        VStack(spacing: 0) {
            if showFindInPage && !tab.isShowingStartPage {
                FindInPageBar(
                    query: $findQuery,
                    matchCount: findMatchCount,
                    onQueryChange: { query in
                        Task {
                            findMatchCount = await tab.findInPage(query)
                        }
                    },
                    onClose: {
                        findQuery = ""
                        findMatchCount = 0
                        showFindInPage = false
                        Task { _ = await tab.findInPage("") }
                    }
                )
            }

            ZStack {
                if tab.isShowingStartPage {
                    StartPageView(
                        tab: tab,
                        searchEngine: tabManager.settings.searchEngine,
                        onSubmitQuery: { query in
                            tabManager.navigateActiveTab(input: query)
                        },
                        onOpenIsolationTest: {
                            tab.loadIsolationTestPage()
                        },
                        onInspectProfile: {
                            showProfileInspector = true
                        }
                    )
                } else {
                    WebViewContainer(webView: tab.webView)
                        .ignoresSafeArea(.container, edges: [])

                    if let errorText = tab.lastErrorMessage {
                        errorBanner(errorText)
                    }

                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            BottomToolbarView(
                tab: tab,
                tabCount: tabManager.tabs.count,
                accent: accent,
                addressText: $addressText,
                isEditingAddress: $isEditingAddress,
                addressFocus: addressFocus,
                onSubmitAddress: {
                    let query = addressText
                    isEditingAddress = false
                    addressFocus.wrappedValue = false
                    tabManager.navigateActiveTab(input: query)
                },
                onInspectProfile: {
                    showProfileInspector = true
                },
                onNewIsolatedTab: {
                    isEditingAddress = false
                    addressFocus.wrappedValue = false
                    showFindInPage = false
                    tabManager.createIsolatedTab(activate: true)
                    let generator = UIImpactFeedbackGenerator(style: .light)
                    generator.impactOccurred()
                },
                onOpenCurrentInNewTab: {
                    isEditingAddress = false
                    addressFocus.wrappedValue = false
                    showFindInPage = false
                    tabManager.openCurrentPageInNewIsolatedTab()
                },
                onShowTabSwitcher: {
                    tab.captureSnapshot()
                    isEditingAddress = false
                    addressFocus.wrappedValue = false
                    showTabSwitcher = true
                },
                onToggleFindInPage: {
                    showFindInPage.toggle()
                    if !showFindInPage {
                        findQuery = ""
                        findMatchCount = 0
                        Task { _ = await tab.findInPage("") }
                    }
                },
                onRelaunchWithNewProfile: {
                    Task {
                        await tabManager.resetActiveTabProfile()
                    }
                },
                onOpenNativePlayer: {
                    launchNativePlayer()
                },
                onOpenSettings: {
                    showSettings = true
                }
            )
        }
    }

    private func launchNativePlayer() {
        Task {
            if let stream = await tab.buildNativeVideoStream() {
                onLaunchNativePlayer(stream)
            } else {
                tabManager.showToast("Видеопоток на странице ещё не обнаружен — нажмите Play на видео")
            }
        }
    }

    private func errorBanner(_ message: String) -> some View {
        VStack {
            HStack(spacing: 10) {
                Image(systemName: "wifi.exclamationmark")
                    .foregroundStyle(.orange)
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                Spacer()
                Button("Повторить") {
                    tab.reload()
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(accent)
            }
            .padding(12)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.orange.opacity(0.4), lineWidth: 1)
            )
            .padding(.horizontal, 14)
            .padding(.top, 10)
            Spacer()
        }
    }
}
