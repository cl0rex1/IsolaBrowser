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
                    settings: tabManager.settings,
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

            // Ephemeral toast (profile reset, burn all, copy…)
            if let toast = tabManager.burnToastMessage {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(tabManager.activeTab?.profile.accentColor ?? .accentColor)
                        .bounce(on: toast)
                    Text(toast)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .glassSurface(in: Capsule())
                .padding(.top, 8)
                .padding(.horizontal, 24)
                .transition(.move(edge: .top).combined(with: .scale(scale: 0.8, anchor: .top)).combined(with: .opacity))
                .zIndex(10)
            }
        }
        .animation(.isolaBouncy, value: tabManager.burnToastMessage)
        .preferredColorScheme((AppTheme(rawValue: themeRaw) ?? .system).colorScheme)
        .onDeviceTranslationHost(tabManager.translator.onDevice)
        .sheet(isPresented: $showTabSwitcher) {
            TabSwitcherView(tabManager: tabManager)
                .presentationDragIndicator(.visible)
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
                },
                onOpenURL: { url in
                    showSettings = false
                    tabManager.createIsolatedTab(url: url, activate: true)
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
    @ObservedObject var settings: PrivacySettings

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

    @State private var isToolbarCollapsed = false
    @State private var toolbarHeight: CGFloat = 120

    var body: some View {
        ZStack(alignment: .bottom) {
            ZStack {
                if tab.isShowingStartPage {
                    StartPageView(
                        tab: tab,
                        searchEngine: tabManager.settings.searchEngine,
                        accent: accent,
                        bottomInset: toolbarHeight,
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
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
                } else {
                    WebViewContainer(
                        webView: tab.webView,
                        bottomInset: toolbarHeight,
                        onScrollCollapse: { collapsed in
                            guard !isEditingAddress else { return }
                            isToolbarCollapsed = collapsed
                        }
                    )
                    .ignoresSafeArea(.container, edges: .bottom)
                    .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.easeInOut(duration: 0.25), value: tab.isShowingStartPage)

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
                    .transition(.move(edge: .top).combined(with: .opacity))
                }

                if let errorText = tab.lastErrorMessage, !tab.isShowingStartPage {
                    errorBanner(errorText)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }

                if let insecure = tab.insecureBlockedURL {
                    insecureBanner(insecure)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }

                if let language = tab.translationOffer, !tab.isShowingStartPage {
                    translationOfferBanner(language)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }

                Spacer(minLength: 0)
            }
            .animation(.isolaSnappy, value: showFindInPage)
            .animation(.isolaSnappy, value: tab.lastErrorMessage)
            .animation(.isolaSnappy, value: tab.translationOffer)
            .animation(.isolaSnappy, value: tab.insecureBlockedURL)

            BottomToolbarView(
                tab: tab,
                tabCount: tabManager.tabs.count,
                accent: accent,
                isProxyActive: settings.isProxyActive,
                isCollapsed: isToolbarCollapsed,
                addressText: $addressText,
                isEditingAddress: $isEditingAddress,
                addressFocus: addressFocus,
                onExpand: {
                    Haptics.soft()
                    isToolbarCollapsed = false
                },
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
            .background(
                GeometryReader { geo in
                    Color.clear.preference(key: ToolbarHeightKey.self, value: geo.size.height)
                }
            )
        }
        .onPreferenceChange(ToolbarHeightKey.self) { height in
            // Keep the inset of the expanded bar so content doesn't jump while it collapses.
            if !isToolbarCollapsed { toolbarHeight = height + 8 }
        }
        .onChange(of: tab.id) { _ in isToolbarCollapsed = false }
        .onChange(of: tab.isLoading) { loading in
            if loading { isToolbarCollapsed = false }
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

    private func insecureBanner(_ url: URL) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "lock.slash.fill")
                    .font(.title3)
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Нет защищённого соединения")
                        .font(.subheadline.weight(.semibold))
                    Text("\(url.host ?? "Сайт") не поддерживает HTTPS. Всё, что вы введёте, можно перехватить.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 10) {
                Button {
                    Haptics.tap()
                    tab.dismissInsecureWarning()
                    if tab.canGoBack { tab.goBack() }
                } label: {
                    Text("Не открывать")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Color(.systemBackground))
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .background(accent, in: Capsule())
                }
                .buttonStyle(PressScaleStyle(scale: 0.95))
                Button {
                    Haptics.warning()
                    tab.openInsecureAnyway()
                } label: {
                    Text("Открыть по HTTP")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.orange)
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .background(Color.orange.opacity(0.12), in: Capsule())
                }
                .buttonStyle(PressScaleStyle(scale: 0.95))
            }
        }
        .padding(14)
        .glassSurface(in: RoundedRectangle(cornerRadius: 24, style: .continuous), tint: Color.orange.opacity(0.12))
        .padding(.horizontal, 12)
        .padding(.top, 6)
    }

    private func translationOfferBanner(_ language: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "character.bubble.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(accent)
            VStack(alignment: .leading, spacing: 1) {
                Text("Перевести страницу?")
                    .font(.footnote.weight(.semibold))
                Text("\(TranslationLanguages.name(for: language)) → \(TranslationLanguages.name(for: settings.translationTarget))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Button {
                Haptics.tap()
                tab.translatePage()
            } label: {
                Text("Перевести")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Color(.systemBackground))
                    .padding(.horizontal, 14)
                    .frame(height: 32)
                    .background(accent, in: Capsule())
            }
            .buttonStyle(PressScaleStyle())
            Button {
                tab.dismissTranslationOffer()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityLabel("Не переводить")
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .glassSurface(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.top, 6)
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "wifi.exclamationmark")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.orange)
            Text(message)
                .font(.footnote)
                .foregroundStyle(.primary)
                .lineLimit(2)
            Spacer(minLength: 4)
            Button("Повторить") {
                Haptics.tap()
                tab.reload()
            }
            .font(.footnote.weight(.bold))
            .foregroundStyle(accent)
            .buttonStyle(PressScaleStyle())
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .glassSurface(in: RoundedRectangle(cornerRadius: 22, style: .continuous), tint: Color.orange.opacity(0.15))
        .padding(.horizontal, 12)
        .padding(.top, 6)
    }
}

private struct ToolbarHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
