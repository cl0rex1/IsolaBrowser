import Foundation
import SwiftUI
import UIKit
import WebKit

/// Represents a JS dialog (alert/confirm/prompt) requested by a webpage.
struct WebDialogRequest: Identifiable {
    enum Kind {
        case alert(message: String, completion: () -> Void)
        case confirm(message: String, completion: (Bool) -> Void)
        case prompt(message: String, defaultText: String?, completion: (String?) -> Void)
    }

    let id = UUID()
    let originHost: String
    let kind: Kind
}

/// Snapshot of data stored strictly inside a single tab's ephemeral WKWebsiteDataStore.
struct TabSandboxReport: Equatable {
    let profileCode: String
    let isPersistent: Bool
    let cookies: [HTTPCookie]
    let dataRecordDomains: [String]
    let capturedAt: Date

    static func == (lhs: TabSandboxReport, rhs: TabSandboxReport) -> Bool {
        lhs.profileCode == rhs.profileCode &&
        lhs.isPersistent == rhs.isPersistent &&
        lhs.cookies.count == rhs.cookies.count &&
        lhs.dataRecordDomains == rhs.dataRecordDomains &&
        lhs.capturedAt == rhs.capturedAt
    }
}

/// A single browser tab backed by its OWN completely isolated, non-persistent WKWebsiteDataStore.
///
/// Key privacy guarantee:
/// Every `BrowserTab` calls `WKWebsiteDataStore.nonPersistent()` independently, creating a unique
/// in-memory container for cookies, localStorage, sessionStorage, IndexedDB, Cache API, HTTP cache,
/// and Service Workers. Nothing is ever shared across tabs and nothing is written to disk.
@MainActor
final class BrowserTab: NSObject, ObservableObject, Identifiable {
    let id: UUID

    @Published private(set) var profile: ProfileIdentity
    @Published private(set) var currentURL: URL?
    @Published private(set) var title: String = "Новая вкладка"
    @Published private(set) var isLoading: Bool = false
    @Published private(set) var estimatedProgress: Double = 0
    @Published private(set) var canGoBack: Bool = false
    @Published private(set) var canGoForward: Bool = false
    @Published private(set) var isSecure: Bool = true
    @Published private(set) var isDesktopMode: Bool = false
    @Published private(set) var isShowingStartPage: Bool = true
    @Published private(set) var isShowingIsolationTest: Bool = false
    @Published private(set) var snapshot: UIImage?
    @Published private(set) var cookieCount: Int = 0
    @Published private(set) var lastErrorMessage: String?
    @Published private(set) var detectedMediaURL: URL?

    private var detectedMediaReferer: String?
    private var mediaProxy: WeakScriptMessageProxy?

    /// Dedicated ephemeral data store unique to THIS tab.
    private(set) var dataStore: WKWebsiteDataStore
    private(set) var configuration: WKWebViewConfiguration
    @Published private(set) var webView: WKWebView

    private var observers: [NSKeyValueObservation] = []
    private var refreshControl: UIRefreshControl?
    private weak var settings: PrivacySettings?
    private var isDestroyed = false

    /// Called when a page requests a new window (`target="_blank"` / `window.open`).
    /// Handled by spawning a brand-new isolated tab rather than sharing this tab's profile.
    var onRequestNewIsolatedTab: ((URL) -> Void)?

    /// Called when a webpage triggers JS alert/confirm/prompt.
    var onJavaScriptDialog: ((WebDialogRequest) -> Void)?

    init(
        settings: PrivacySettings,
        contentRuleList: WKContentRuleList? = nil,
        colorSeed: Int? = nil
    ) {
        self.id = UUID()
        self.profile = ProfileIdentity(colorSeed: colorSeed)
        self.settings = settings

        // 1. Allocate a BRAND NEW, non-persistent (RAM-only) WebsiteDataStore strictly for this tab.
        let isolatedStore = WKWebsiteDataStore.nonPersistent()
        let config = Self.makeConfiguration(
            dataStore: isolatedStore,
            settings: settings,
            contentRuleList: contentRuleList
        )
        let wv = Self.makeWebView(configuration: config)

        self.dataStore = isolatedStore
        self.configuration = config
        self.webView = wv

        super.init()

        installMediaScriptHandler(on: config.userContentController)
        configureWebViewDelegatesAndObservers()
    }

    private func installMediaScriptHandler(on controller: WKUserContentController) {
        controller.removeScriptMessageHandler(forName: OverlayBypassScript.mediaMessageHandlerName)
        let proxy = WeakScriptMessageProxy { [weak self] message in
            guard let body = message.body as? [String: Any],
                  let urlString = body["url"] as? String,
                  let url = URL(string: urlString) else {
                return
            }
            let referer = body["referer"] as? String
            Task { @MainActor [weak self] in
                guard let self else { return }
                // Prefer HLS master/media playlists (.m3u8) over auxiliary mp4 clips
                if let current = self.detectedMediaURL,
                   current.absoluteString.lowercased().contains(".m3u8"),
                   !url.absoluteString.lowercased().contains(".m3u8") {
                    return
                }
                self.detectedMediaURL = url
                self.detectedMediaReferer = referer
            }
        }
        self.mediaProxy = proxy
        controller.add(proxy, name: OverlayBypassScript.mediaMessageHandlerName)
    }

    private static func makeConfiguration(
        dataStore: WKWebsiteDataStore,
        settings: PrivacySettings,
        contentRuleList: WKContentRuleList?
    ) -> WKWebViewConfiguration {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = dataStore
        config.allowsInlineMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = [.all]
        config.upgradeKnownHostsToHTTPS = settings.upgradeToHTTPS
        config.defaultWebpagePreferences.allowsContentJavaScript = settings.javascriptEnabled
        config.applicationNameForUserAgent = "Version/17.0 Mobile/15E148 Safari/604.1"

        let userContentController = WKUserContentController()
        if (settings.trackerBlockerEnabled || settings.turboSpeedModeEnabled), let ruleList = contentRuleList {
            userContentController.add(ruleList)
        }
        userContentController.addUserScript(
            OverlayBypassScript.makeUserScript(antiOverlayEnabled: settings.antiOverlayBypassEnabled)
        )
        config.userContentController = userContentController
        return config
    }

    private static func makeWebView(configuration: WKWebViewConfiguration) -> WKWebView {
        let wv = WKWebView(frame: .zero, configuration: configuration)
        wv.allowsBackForwardNavigationGestures = true
        wv.allowsLinkPreview = false
        wv.isOpaque = false
        wv.backgroundColor = UIColor.systemBackground
        wv.scrollView.backgroundColor = UIColor.systemBackground
        return wv
    }

    private func configureWebViewDelegatesAndObservers() {
        webView.navigationDelegate = self
        webView.uiDelegate = self

        let rc = UIRefreshControl()
        rc.addTarget(self, action: #selector(handlePullToRefresh), for: .valueChanged)
        webView.scrollView.refreshControl = rc
        self.refreshControl = rc

        observers = [
            webView.observe(\.title, options: [.new]) { [weak self] webView, _ in
                let newTitle = webView.title
                Task { @MainActor [weak self] in
                    guard let self, !self.isShowingStartPage else { return }
                    if let newTitle, !newTitle.isEmpty {
                        self.title = newTitle
                    } else if let host = self.currentURL?.host {
                        self.title = host
                    }
                }
            },
            webView.observe(\.url, options: [.new]) { [weak self] webView, _ in
                let newURL = webView.url
                let secure = webView.hasOnlySecureContent || newURL?.scheme == "https"
                Task { @MainActor [weak self] in
                    guard let self, !self.isShowingStartPage else { return }
                    if !self.isShowingIsolationTest {
                        self.currentURL = newURL
                    }
                    self.isSecure = secure
                }
            },
            webView.observe(\.isLoading, options: [.new]) { [weak self] webView, _ in
                let loading = webView.isLoading
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isLoading = loading
                    if !loading {
                        self.refreshControl?.endRefreshing()
                        await self.refreshCookieCount()
                    }
                }
            },
            webView.observe(\.estimatedProgress, options: [.new]) { [weak self] webView, _ in
                let progress = webView.estimatedProgress
                Task { @MainActor [weak self] in
                    self?.estimatedProgress = progress
                }
            },
            webView.observe(\.canGoBack, options: [.new]) { [weak self] webView, _ in
                let back = webView.canGoBack
                Task { @MainActor [weak self] in
                    self?.canGoBack = back
                }
            },
            webView.observe(\.canGoForward, options: [.new]) { [weak self] webView, _ in
                let forward = webView.canGoForward
                Task { @MainActor [weak self] in
                    self?.canGoForward = forward
                }
            }
        ]
    }

    @objc private func handlePullToRefresh() {
        reload()
    }

    // MARK: - Navigation

    func load(url: URL) {
        lastErrorMessage = nil

        if url.absoluteString.lowercased() == IsolationTestPage.virtualURLString {
            loadIsolationTestPage()
            return
        }

        let finalURL: URL
        if settings?.stripTrackingParameters == true {
            finalURL = URLSanitizer.stripTrackingParameters(from: url)
        } else {
            finalURL = url
        }

        isShowingStartPage = false
        isShowingIsolationTest = false
        detectedMediaURL = nil
        detectedMediaReferer = nil
        currentURL = finalURL
        title = finalURL.host ?? finalURL.absoluteString
        isSecure = finalURL.scheme?.lowercased() == "https"

        var request = URLRequest(url: finalURL)
        request.cachePolicy = .useProtocolCachePolicy
        webView.load(request)
    }

    /// Loads the built-in self-contained HTML sandbox test page under a consistent local origin
    /// so users can directly verify that cookies and localStorage never leak across tabs.
    func loadIsolationTestPage() {
        lastErrorMessage = nil
        isShowingStartPage = false
        isShowingIsolationTest = true
        currentURL = URL(string: IsolationTestPage.virtualURLString)
        title = "Тест изоляции • \(profile.shortCode)"
        isSecure = true

        let html = IsolationTestPage.renderHTML(profileCode: profile.shortCode)
        // Use a fixed HTTPS baseURL so browsers allow cookies, localStorage, and IndexedDB APIs.
        webView.loadHTMLString(html, baseURL: IsolationTestPage.testOriginURL)
    }

    func goBack() {
        if webView.canGoBack {
            webView.goBack()
        }
    }

    func goForward() {
        if webView.canGoForward {
            webView.goForward()
        }
    }

    func reload() {
        if isShowingIsolationTest {
            loadIsolationTestPage()
        } else if webView.url != nil {
            webView.reload()
        } else if let currentURL {
            load(url: currentURL)
        }
    }

    // MARK: - Translation

    /// URL the user was on before translating; used by "Показать оригинал".
    @Published private(set) var untranslatedURL: URL?

    var isTranslated: Bool {
        currentURL?.host?.lowercased().hasSuffix(".translate.goog") == true
    }

    /// Routes the page through Google's web proxy, which keeps translating as you follow links.
    /// The request still runs inside this tab's isolated profile.
    func toggleTranslation() {
        if isTranslated {
            if let original = untranslatedURL {
                untranslatedURL = nil
                load(url: original)
            } else {
                goBack()
            }
            return
        }
        guard !isShowingStartPage, !isShowingIsolationTest,
              let url = currentURL, let translated = Self.translationURL(for: url) else { return }
        load(url: translated)
        untranslatedURL = url
    }

    static func translationURL(for url: URL, targetLanguage: String? = nil) -> URL? {
        guard let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme) else { return nil }
        let lang = targetLanguage ?? Locale.preferredLanguages.first.map { String($0.prefix(2)) } ?? "ru"
        var components = URLComponents(string: "https://translate.google.com/translate")!
        components.queryItems = [
            URLQueryItem(name: "sl", value: "auto"),
            URLQueryItem(name: "tl", value: lang),
            URLQueryItem(name: "u", value: url.absoluteString)
        ]
        return components.url
    }

    func stopLoading() {
        webView.stopLoading()
        refreshControl?.endRefreshing()
    }

    func toggleDesktopMode() {
        isDesktopMode.toggle()
        if isDesktopMode {
            webView.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"
        } else {
            webView.customUserAgent = nil
        }
        reload()
    }

    func applyContentRuleList(_ ruleList: WKContentRuleList?, enabled: Bool) {
        let controller = webView.configuration.userContentController
        controller.removeAllContentRuleLists()
        if enabled, let ruleList {
            controller.add(ruleList)
        }
    }

    func applyJavaScriptSetting(_ enabled: Bool) {
        webView.configuration.defaultWebpagePreferences.allowsContentJavaScript = enabled
    }

    func applyOverlayBypassSetting(_ enabled: Bool) {
        let controller = webView.configuration.userContentController
        controller.removeAllUserScripts()
        controller.addUserScript(OverlayBypassScript.makeUserScript(antiOverlayEnabled: enabled))
    }

    /// Suspends background tab media playback to save bandwidth and CPU for the active tab.
    func setMediaSuspended(_ suspended: Bool) {
        guard !isDestroyed else { return }
        webView.setAllMediaPlaybackSuspended(suspended)
    }

    /// Builds a hardware-accelerated native AVPlayer stream payload scoped strictly to THIS tab's cookies.
    func buildNativeVideoStream() async -> DetectedVideoStream? {
        var streamURL = detectedMediaURL

        if streamURL == nil {
            if let extracted = try? await webView.evaluateJavaScript(OverlayBypassScript.extractActiveMediaJS) as? String,
               !extracted.isEmpty,
               let parsed = URL(string: extracted) {
                streamURL = parsed
                detectedMediaURL = parsed
            }
        }

        guard let finalURL = streamURL else { return nil }
        _ = try? await webView.evaluateJavaScript(OverlayBypassScript.pauseAllMediaJS)

        let allCookies = await fetchAllCookies()
        let host = finalURL.host?.lowercased() ?? ""
        let matchingCookies = allCookies.filter { cookie in
            let domain = cookie.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
            return !domain.isEmpty && (host == domain || host.hasSuffix("." + domain))
        }
        let cookieHeader = matchingCookies.isEmpty
            ? nil
            : matchingCookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")

        let ua: String?
        if let customUA = webView.customUserAgent {
            ua = customUA
        } else {
            ua = try? await webView.evaluateJavaScript("navigator.userAgent") as? String
        }

        return DetectedVideoStream(
            url: finalURL,
            referer: detectedMediaReferer ?? currentURL?.absoluteString,
            userAgent: ua,
            cookieHeader: cookieHeader
        )
    }

    // MARK: - Find in Page

    func findInPage(_ query: String) async -> Int {
        let escaped = query
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
            .replacingOccurrences(of: "\n", with: " ")

        let js: String
        if escaped.isEmpty {
            js = """
            (function() {
                document.querySelectorAll('mark.__isola_find').forEach(function(el) {
                    var parent = el.parentNode;
                    parent.replaceChild(document.createTextNode(el.textContent), el);
                    parent.normalize();
                });
                return 0;
            })();
            """
        } else {
            js = """
            (function() {
                document.querySelectorAll('mark.__isola_find').forEach(function(el) {
                    var parent = el.parentNode;
                    parent.replaceChild(document.createTextNode(el.textContent), el);
                    parent.normalize();
                });
                var query = '\(escaped)'.toLowerCase();
                var count = 0;
                var firstMark = null;
                var walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, null, false);
                var nodes = [];
                while (walker.nextNode()) {
                    var n = walker.currentNode;
                    if (n.parentElement && !['SCRIPT','STYLE','NOSCRIPT','TEXTAREA'].includes(n.parentElement.tagName)) {
                        nodes.push(n);
                    }
                }
                nodes.forEach(function(node) {
                    var text = node.nodeValue;
                    var lower = text.toLowerCase();
                    var idx = lower.indexOf(query);
                    if (idx === -1) return;
                    var frag = document.createDocumentFragment();
                    var last = 0;
                    while (idx !== -1) {
                        if (idx > last) frag.appendChild(document.createTextNode(text.slice(last, idx)));
                        var mark = document.createElement('mark');
                        mark.className = '__isola_find';
                        mark.style.backgroundColor = '#FACC15';
                        mark.style.color = '#111827';
                        mark.style.borderRadius = '2px';
                        mark.textContent = text.slice(idx, idx + query.length);
                        frag.appendChild(mark);
                        if (!firstMark) firstMark = mark;
                        count++;
                        last = idx + query.length;
                        idx = lower.indexOf(query, last);
                    }
                    if (last < text.length) frag.appendChild(document.createTextNode(text.slice(last)));
                    node.parentNode.replaceChild(frag, node);
                });
                if (firstMark) firstMark.scrollIntoView({ behavior: 'smooth', block: 'center' });
                return count;
            })();
            """
        }

        do {
            let result = try await webView.evaluateJavaScript(js)
            return result as? Int ?? 0
        } catch {
            return 0
        }
    }

    // MARK: - Sandbox Inspection & Per-Tab Reset

    func refreshCookieCount() async {
        guard !isDestroyed else { return }
        let cookies = await fetchAllCookies()
        self.cookieCount = cookies.count
    }

    func fetchAllCookies() async -> [HTTPCookie] {
        await withCheckedContinuation { continuation in
            dataStore.httpCookieStore.getAllCookies { cookies in
                continuation.resume(returning: cookies)
            }
        }
    }

    func inspectSandbox() async -> TabSandboxReport {
        let cookies = await fetchAllCookies()
        let records: [WKWebsiteDataRecord] = await withCheckedContinuation { continuation in
            dataStore.fetchDataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes()) { records in
                continuation.resume(returning: records)
            }
        }
        self.cookieCount = cookies.count
        return TabSandboxReport(
            profileCode: profile.shortCode,
            isPersistent: dataStore.isPersistent,
            cookies: cookies.sorted { $0.domain < $1.domain },
            dataRecordDomains: records.map(\.displayName).sorted(),
            capturedAt: Date()
        )
    }

    /// Wipes all cookies & storage inside ONLY this tab's profile without touching other tabs.
    func clearThisTabDataOnly() async {
        await Self.purgeDataStore(dataStore)
        self.cookieCount = 0
    }

    /// Destroys this tab's current ephemeral profile and swaps in a BRAND NEW `WKWebsiteDataStore.nonPersistent()`
    /// and fresh `WKWebView`, then reloads the current page with zero remnants of the old session.
    func resetProfile(contentRuleList: WKContentRuleList?) async {
        guard let settings else { return }
        let urlToReload = currentURL
        let wasIsolationTest = isShowingIsolationTest
        let wasStartPage = isShowingStartPage

        let oldStore = dataStore
        let oldWebView = webView

        observers.removeAll()
        oldWebView.stopLoading()
        oldWebView.navigationDelegate = nil
        oldWebView.uiDelegate = nil
        oldWebView.configuration.userContentController.removeScriptMessageHandler(forName: OverlayBypassScript.mediaMessageHandlerName)
        oldWebView.removeFromSuperview()

        Task {
            await Self.purgeDataStore(oldStore)
        }

        let newProfile = ProfileIdentity()
        let newStore = WKWebsiteDataStore.nonPersistent()
        let newConfig = Self.makeConfiguration(
            dataStore: newStore,
            settings: settings,
            contentRuleList: contentRuleList
        )
        let newWebView = Self.makeWebView(configuration: newConfig)

        self.profile = newProfile
        self.dataStore = newStore
        self.configuration = newConfig
        self.webView = newWebView
        self.cookieCount = 0
        self.detectedMediaURL = nil
        self.detectedMediaReferer = nil
        self.canGoBack = false
        self.canGoForward = false
        self.estimatedProgress = 0
        self.snapshot = nil

        installMediaScriptHandler(on: newConfig.userContentController)
        configureWebViewDelegatesAndObservers()

        if wasIsolationTest {
            loadIsolationTestPage()
        } else if !wasStartPage, let urlToReload {
            load(url: urlToReload)
        }
    }

    // MARK: - Snapshot

    func captureSnapshot() {
        guard !isShowingStartPage, webView.bounds.width > 0, webView.bounds.height > 0 else { return }
        let config = WKSnapshotConfiguration()
        config.afterScreenUpdates = false
        webView.takeSnapshot(with: config) { [weak self] image, _ in
            Task { @MainActor [weak self] in
                if let image {
                    self?.snapshot = image
                }
            }
        }
    }

    // MARK: - Complete Destruction

    /// Permanently tears down the WebView and actively wipes its non-persistent data store.
    func destroy() {
        guard !isDestroyed else { return }
        isDestroyed = true

        observers.removeAll()
        refreshControl = nil

        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.configuration.userContentController.removeAllUserScripts()
        webView.configuration.userContentController.removeAllContentRuleLists()
        webView.configuration.userContentController.removeScriptMessageHandler(forName: OverlayBypassScript.mediaMessageHandlerName)
        mediaProxy = nil
        webView.loadHTMLString("", baseURL: nil)
        webView.removeFromSuperview()

        let storeToPurge = dataStore
        Task {
            await Self.purgeDataStore(storeToPurge)
        }
    }

    private static func purgeDataStore(_ store: WKWebsiteDataStore) async {
        let cookies: [HTTPCookie] = await withCheckedContinuation { continuation in
            store.httpCookieStore.getAllCookies { cookies in
                continuation.resume(returning: cookies)
            }
        }
        for cookie in cookies {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                store.httpCookieStore.delete(cookie) {
                    continuation.resume()
                }
            }
        }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast) {
                continuation.resume()
            }
        }
    }
}

// MARK: - WKNavigationDelegate

extension BrowserTab: WKNavigationDelegate {
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }

        // External non-web schemes (tel:, mailto:, etc.)
        if let scheme = url.scheme?.lowercased(),
           !["http", "https", "about", "data", "blob"].contains(scheme) {
            if ["mailto", "tel", "sms"].contains(scheme) {
                UIApplication.shared.open(url)
            }
            decisionHandler(.cancel)
            return
        }

        // Strip tracking parameters on user-initiated main-frame link clicks
        if settings?.stripTrackingParameters == true,
           navigationAction.targetFrame?.isMainFrame == true,
           navigationAction.navigationType == .linkActivated {
            let cleaned = URLSanitizer.stripTrackingParameters(from: url)
            if cleaned != url {
                decisionHandler(.cancel)
                load(url: cleaned)
                return
            }
        }

        // Handle target="_blank" links as brand-new isolated tabs if requested
        if navigationAction.targetFrame == nil {
            if settings?.isolateBlankTargets == true {
                onRequestNewIsolatedTab?(url)
                decisionHandler(.cancel)
                return
            } else {
                load(url: url)
                decisionHandler(.cancel)
                return
            }
        }

        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        lastErrorMessage = nil
        refreshControl?.endRefreshing()
        Task {
            await refreshCookieCount()
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handleNavigationError(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handleNavigationError(error)
    }

    private func handleNavigationError(_ error: Error) {
        let nsError = error as NSError
        // Ignore cancelled navigations (e.g. fast redirects or manual stop)
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
            return
        }
        // Ignore WebKit frame load interrupted by policy change
        if nsError.domain == "WebKitErrorDomain" && nsError.code == 102 {
            return
        }
        refreshControl?.endRefreshing()
        lastErrorMessage = error.localizedDescription
    }
}

// MARK: - WKUIDelegate

extension BrowserTab: WKUIDelegate {
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        // CRITICAL ISOLATION GUARANTEE:
        // Never return a WKWebView constructed with WebKit's passed-in `configuration`,
        // because WebKit links it to the opener tab's WKWebsiteDataStore and `window.opener`!
        // Instead, spawn a brand-new BrowserTab with its OWN `WKWebsiteDataStore.nonPersistent()`.
        if let url = navigationAction.request.url {
            if settings?.isolateBlankTargets == true {
                onRequestNewIsolatedTab?(url)
            } else {
                load(url: url)
            }
        }
        return nil
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping () -> Void
    ) {
        let host = frame.request.url?.host ?? "Страница"
        if let onJavaScriptDialog {
            onJavaScriptDialog(WebDialogRequest(originHost: host, kind: .alert(message: message, completion: completionHandler)))
        } else {
            completionHandler()
        }
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (Bool) -> Void
    ) {
        let host = frame.request.url?.host ?? "Страница"
        if let onJavaScriptDialog {
            onJavaScriptDialog(WebDialogRequest(originHost: host, kind: .confirm(message: message, completion: completionHandler)))
        } else {
            completionHandler(false)
        }
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptTextInputPanelWithPrompt prompt: String,
        defaultText: String?,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (String?) -> Void
    ) {
        let host = frame.request.url?.host ?? "Страница"
        if let onJavaScriptDialog {
            onJavaScriptDialog(WebDialogRequest(originHost: host, kind: .prompt(message: prompt, defaultText: defaultText, completion: completionHandler)))
        } else {
            completionHandler(nil)
        }
    }
}

// MARK: - Weak WKScriptMessageHandler Proxy

private final class WeakScriptMessageProxy: NSObject, WKScriptMessageHandler {
    private let handler: (WKScriptMessage) -> Void

    init(handler: @escaping (WKScriptMessage) -> Void) {
        self.handler = handler
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        handler(message)
    }
}
