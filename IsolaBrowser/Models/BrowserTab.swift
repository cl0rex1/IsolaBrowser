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

    private var mediaProxy: WeakScriptMessageProxy?

    enum TranslationState: Equatable {
        case idle, translating, translated
    }

    /// In-page translation status of the current document.
    @Published private(set) var translationState: TranslationState = .idle
    /// Language code of a foreign page we offer to translate (drives the banner).
    @Published private(set) var translationOffer: String?

    /// Shared translator owned by `TabManager`.
    weak var translator: PageTranslator?
    var onToast: ((String) -> Void)?

    private var translateProxy: WeakScriptMessageProxy?
    /// After a manual translation, further pages in this language are translated automatically.
    private var stickySourceLanguage: String?
    private var pageLanguage: String?
    private var translationQueue: [(id: Int, texts: [String])] = []
    private var translationWorker: Task<Void, Never>?

    /// HTTPS-only mode: an `http://` page whose secure version failed, waiting for the user's decision.
    @Published private(set) var insecureBlockedURL: URL?
    /// Hosts the user explicitly allowed over plain HTTP, for this tab's lifetime only.
    private var httpAllowedHosts: Set<String> = []
    private var pendingHTTPSUpgrade: URL?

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
        installTranslateHandler(on: config.userContentController)
        isolatedStore.httpCookieStore.add(self)
        configureWebViewDelegatesAndObservers()
        applyPageSettings()
        if settings.alwaysDesktopMode {
            isDesktopMode = true
            webView.customUserAgent = Self.desktopUserAgent
        }
    }

    private static let desktopUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"

    private func installTranslateHandler(on controller: WKUserContentController) {
        controller.removeScriptMessageHandler(forName: PageTranslateScript.handlerName, contentWorld: IsolaScriptWorld.world)
        let proxy = WeakScriptMessageProxy { [weak self] message in
            // The handler exists only in the isolated world, so page scripts can't reach it.
            guard message.frameInfo.isMainFrame,
                  let body = message.body as? [String: Any] else { return }
            Task { @MainActor [weak self] in
                self?.handleTranslateMessage(body)
            }
        }
        translateProxy = proxy
        // Registered only in the isolated world: page scripts can't see or call it.
        controller.add(proxy, contentWorld: IsolaScriptWorld.world, name: PageTranslateScript.handlerName)
    }

    private func installMediaScriptHandler(on controller: WKUserContentController) {
        controller.removeScriptMessageHandler(forName: OverlayBypassScript.mediaMessageHandlerName)
        let proxy = WeakScriptMessageProxy { [weak self] message in
            // Page-world handler: any site script can call it, so only plain web URLs are accepted.
            guard let body = message.body as? [String: Any],
                  let urlString = body["url"] as? String,
                  urlString.count < 4096,
                  let url = URL(string: urlString),
                  let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
                  url.host != nil else {
                return
            }
            Task { @MainActor [weak self] in
                guard let self else { return }
                // Prefer HLS master/media playlists (.m3u8) over auxiliary mp4 clips
                if let current = self.detectedMediaURL,
                   current.absoluteString.lowercased().contains(".m3u8"),
                   !url.absoluteString.lowercased().contains(".m3u8") {
                    return
                }
                self.detectedMediaURL = url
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
        installUserScripts(on: userContentController, antiOverlay: settings.antiOverlayBypassEnabled)
        config.userContentController = userContentController
        config.preferences.isFraudulentWebsiteWarningEnabled = true
        if #available(iOS 17.0, *) {
            dataStore.proxyConfigurations = settings.proxyConfigurations()
        }
        return config
    }

    private static func installUserScripts(on controller: WKUserContentController, antiOverlay: Bool) {
        controller.removeAllUserScripts()
        controller.addUserScript(OverlayBypassScript.mediaHookScript())
        if let overlay = OverlayBypassScript.overlayScript(enabled: antiOverlay) {
            controller.addUserScript(overlay)
        }
        controller.addUserScript(PageTranslateScript.makeUserScript())
    }

    private static func makeWebView(configuration: WKWebViewConfiguration) -> WKWebView {
        let wv = WKWebView(frame: .zero, configuration: configuration)
        if #available(iOS 16.4, *) {
            wv.isInspectable = false
        }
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
        insecureBlockedURL = nil
        pendingHTTPSUpgrade = nil
        detectedMediaURL = nil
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

    var isTranslated: Bool { translationState != .idle }

    func toggleTranslation() {
        if isTranslated {
            showOriginal()
        } else {
            translatePage()
        }
    }

    func translatePage() {
        guard !isShowingStartPage, !isShowingIsolationTest, translator != nil else { return }
        translationOffer = nil
        stickySourceLanguage = pageLanguage ?? stickySourceLanguage
        translationState = .translating
        runIsolated(PageTranslateScript.startJS)
    }

    func showOriginal() {
        stickySourceLanguage = nil
        resetTranslation()
        runIsolated(PageTranslateScript.restoreJS)
    }

    func dismissTranslationOffer() {
        translationOffer = nil
    }

    /// New document: forget batches from the old page (the script state is gone with it).
    private func resetTranslation() {
        translationWorker?.cancel()
        translationWorker = nil
        translationQueue.removeAll()
        translationState = .idle
        translationOffer = nil
    }

    private func handleTranslateMessage(_ body: [String: Any]) {
        guard !isDestroyed, let settings else { return }
        switch body["type"] as? String {
        case "lang":
            let sample = body["sample"] as? String ?? ""
            let htmlLang = body["lang"] as? String ?? ""
            guard let language = PageTranslator.detectLanguage(sample: sample, htmlLang: htmlLang) else { return }
            pageLanguage = language
            guard !isShowingIsolationTest,
                  !PageTranslator.isSameLanguage(language, settings.translationTarget),
                  translationState == .idle else { return }
            // Login / payment / code pages are never sent to a translator without an explicit tap.
            let sensitive = body["sensitive"] as? Bool ?? false
            let wantsAuto = settings.autoTranslate || stickySourceLanguage.map({ PageTranslator.isSameLanguage($0, language) }) == true
            if wantsAuto && !(sensitive && settings.translationEngine == .google) {
                translatePage()
            } else if settings.offerTranslation {
                translationOffer = language
            }
        case "batch":
            guard translationState != .idle,
                  let id = body["id"] as? Int,
                  let texts = body["texts"] as? [String] else { return }
            translationQueue.append((id, texts))
            startTranslationWorkerIfNeeded()
        default:
            break
        }
    }

    /// Batches go one at a time so the visible part of the page (sent first) finishes first.
    private func startTranslationWorkerIfNeeded() {
        guard translationWorker == nil else { return }
        translationWorker = Task { [weak self] in
            while let self, !Task.isCancelled, !self.translationQueue.isEmpty {
                let batch = self.translationQueue.removeFirst()
                guard let translator = self.translator else { break }
                do {
                    let translated = try await translator.translate(batch.texts, source: self.pageLanguage ?? self.stickySourceLanguage)
                    guard !Task.isCancelled, self.translationState != .idle,
                          let js = PageTranslateScript.applyJS(batchID: batch.id, texts: translated) else { break }
                    self.runIsolated(js)
                    self.translationState = .translated
                } catch {
                    if !Task.isCancelled, self.translationState == .translating {
                        self.onToast?("Не удалось перевести: \(error.localizedDescription)")
                        self.showOriginal()
                    }
                    break
                }
            }
            self?.translationWorker = nil
        }
    }

    // MARK: - HTTPS-only

    /// User chose to open a site without HTTPS; allowed for this host in this tab only.
    func openInsecureAnyway() {
        guard let url = insecureBlockedURL, let host = url.host?.lowercased() else { return }
        httpAllowedHosts.insert(host)
        insecureBlockedURL = nil
        load(url: url)
    }

    func dismissInsecureWarning() {
        insecureBlockedURL = nil
    }

    nonisolated static func httpsVersion(of url: URL) -> URL? {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == "http" else { return nil }
        components.scheme = "https"
        if components.port == 80 { components.port = nil }
        return components.url
    }

    /// Runs browser JS in the isolated world, where page scripts can't tamper with it.
    private func runIsolated(_ js: String) {
        webView.evaluateJavaScript(js, in: nil, in: IsolaScriptWorld.world, completionHandler: nil)
    }

    private func evaluateIsolated(_ js: String) async -> Any? {
        await withCheckedContinuation { continuation in
            webView.evaluateJavaScript(js, in: nil, in: IsolaScriptWorld.world) { result in
                continuation.resume(returning: try? result.get())
            }
        }
    }

    func applyPageSettings() {
        guard let settings else { return }
        webView.pageZoom = CGFloat(max(50, min(200, settings.pageZoomPercent))) / 100
    }

    func applyProxySettings() {
        guard let settings else { return }
        if #available(iOS 17.0, *) {
            dataStore.proxyConfigurations = settings.proxyConfigurations()
        }
    }

    func stopLoading() {
        webView.stopLoading()
        refreshControl?.endRefreshing()
    }

    func toggleDesktopMode() {
        isDesktopMode.toggle()
        if isDesktopMode {
            webView.customUserAgent = Self.desktopUserAgent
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
        Self.installUserScripts(on: webView.configuration.userContentController, antiOverlay: enabled)
    }

    /// Suspends background tab media playback to save bandwidth and CPU for the active tab.
    func setMediaSuspended(_ suspended: Bool) {
        guard !isDestroyed else { return }
        webView.setAllMediaPlaybackSuspended(suspended)
    }

    /// Builds a hardware-accelerated native AVPlayer stream payload scoped strictly to THIS tab's cookies.
    func buildNativeVideoStream() async -> DetectedVideoStream? {
        var streamURL = detectedMediaURL

        if streamURL == nil,
           let extracted = await evaluateIsolated(OverlayBypassScript.extractActiveMediaJS) as? String,
           let parsed = URL(string: extracted),
           let scheme = parsed.scheme?.lowercased(), ["http", "https"].contains(scheme) {
            streamURL = parsed
            detectedMediaURL = parsed
        }

        guard let finalURL = streamURL else { return nil }
        runIsolated(OverlayBypassScript.pauseAllMediaJS)

        // Cookies go only to the site the user is on (and its subdomains/CDN on the same
        // registrable domain). A forged stream URL pointing elsewhere gets no cookies.
        var cookieHeader: String?
        let streamHost = finalURL.host?.lowercased() ?? ""
        if let pageHost = currentURL?.host?.lowercased(),
           Self.isSameSite(streamHost, pageHost),
           finalURL.scheme?.lowercased() == "https" {
            let matching = await fetchAllCookies().filter { cookie in
                let domain = cookie.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
                return !domain.isEmpty && (streamHost == domain || streamHost.hasSuffix("." + domain))
            }
            if !matching.isEmpty {
                cookieHeader = matching.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
            }
        }

        let ua: String?
        if let customUA = webView.customUserAgent {
            ua = customUA
        } else {
            ua = await evaluateIsolated("navigator.userAgent") as? String
        }

        return DetectedVideoStream(
            url: finalURL,
            referer: currentURL?.absoluteString,
            userAgent: ua,
            cookieHeader: cookieHeader
        )
    }

    /// Same registrable domain, e.g. `video.cdn.example.com` vs `www.example.com`.
    // ponytail: heuristic without the Public Suffix List — two-letter TLDs with a short second
    // label (co.uk, com.br) use three labels. Errs towards "different site" (no cookies sent).
    nonisolated static func isSameSite(_ a: String, _ b: String) -> Bool {
        func site(_ host: String) -> String {
            let labels = host.split(separator: ".")
            guard labels.count > 2 else { return host }
            let tld = labels[labels.count - 1], second = labels[labels.count - 2]
            let take = (tld.count == 2 && second.count <= 3) ? 3 : 2
            return labels.suffix(take).joined(separator: ".")
        }
        guard !a.isEmpty, !b.isEmpty else { return false }
        return site(a) == site(b)
    }

    // MARK: - Find in Page

    func findInPage(_ query: String) async -> Int {
        // JSON-encode the query so no character can break out of the JS string literal.
        let escaped = query.trimmingCharacters(in: .newlines)
        let literal = (try? JSONSerialization.data(withJSONObject: [escaped]))
            .flatMap { String(data: $0, encoding: .utf8) }
            .map { String($0.dropFirst().dropLast()) } ?? "\"\""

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
                var query = \(literal).toLowerCase();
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

        return await evaluateIsolated(js) as? Int ?? 0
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

    // MARK: - Cookie control

    /// Deletes every cookie matching the user's block rules from this tab's store.
    /// Runs whenever the store changes and before each navigation, so a blocked cookie
    /// is gone before the next page request could send it back.
    func purgeBlockedCookies() async {
        let rules = CookieBlockRule.current
        guard !rules.isEmpty, !isDestroyed else { return }
        let blocked = await fetchAllCookies().filter { cookie in
            rules.contains { $0.matches(name: cookie.name, domain: cookie.domain) }
        }
        for cookie in blocked {
            await deleteCookie(cookie)
        }
    }

    func deleteCookie(_ cookie: HTTPCookie) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            dataStore.httpCookieStore.delete(cookie) { continuation.resume() }
        }
        await refreshCookieCount()
    }

    /// Clears cookies, localStorage, sessionStorage, IndexedDB and cache of the current site
    /// (and its subdomains) in this tab only, then reloads it — like a first visit.
    func clearCurrentSiteData() async {
        guard let host = currentURL?.host?.lowercased() else { return }
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        let records: [WKWebsiteDataRecord] = await withCheckedContinuation { continuation in
            dataStore.fetchDataRecords(ofTypes: types) { continuation.resume(returning: $0) }
        }
        let siteRecords = records.filter { Self.isSameSite($0.displayName.lowercased(), host) }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            dataStore.removeData(ofTypes: types, for: siteRecords) { continuation.resume() }
        }
        for cookie in await fetchAllCookies() {
            let domain = cookie.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
            if Self.isSameSite(domain, host) {
                await deleteCookie(cookie)
            }
        }
        await refreshCookieCount()
        reload()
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
        oldWebView.configuration.userContentController.removeScriptMessageHandler(forName: PageTranslateScript.handlerName, contentWorld: IsolaScriptWorld.world)
        resetTranslation()
        stickySourceLanguage = nil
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
        self.canGoBack = false
        self.canGoForward = false
        self.estimatedProgress = 0
        self.snapshot = nil

        oldStore.httpCookieStore.remove(self)
        newStore.httpCookieStore.add(self)
        installMediaScriptHandler(on: newConfig.userContentController)
        installTranslateHandler(on: newConfig.userContentController)
        configureWebViewDelegatesAndObservers()
        applyPageSettings()
        if isDesktopMode { newWebView.customUserAgent = Self.desktopUserAgent }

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
        webView.configuration.userContentController.removeScriptMessageHandler(forName: PageTranslateScript.handlerName, contentWorld: IsolaScriptWorld.world)
        mediaProxy = nil
        translateProxy = nil
        translationWorker?.cancel()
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

        let scheme = url.scheme?.lowercased() ?? ""
        let isMainFrame = navigationAction.targetFrame?.isMainFrame == true

        // External non-web schemes (tel:, mailto:, sms:) open other apps only on a real tap.
        if !["http", "https", "about", "data", "blob"].contains(scheme) {
            if ["mailto", "tel", "sms"].contains(scheme), navigationAction.navigationType == .linkActivated {
                UIApplication.shared.open(url)
            }
            decisionHandler(.cancel)
            return
        }

        // Top-level data: pages are a classic phishing trick (fake login with no real origin).
        if scheme == "data", isMainFrame {
            decisionHandler(.cancel)
            return
        }

        // HTTPS-only: try the secure version first; fall back only if the user agrees.
        if isMainFrame, scheme == "http", settings?.httpsOnlyMode == true,
           let host = url.host?.lowercased(), !httpAllowedHosts.contains(host) {
            if pendingHTTPSUpgrade?.host?.lowercased() == host {
                // The secure version redirected back to http: the site has no working HTTPS.
                decisionHandler(.cancel)
                insecureBlockedURL = pendingHTTPSUpgrade
                pendingHTTPSUpgrade = nil
                return
            }
            if let secure = Self.httpsVersion(of: url) {
                decisionHandler(.cancel)
                pendingHTTPSUpgrade = url
                insecureBlockedURL = nil
                webView.load(URLRequest(url: secure))
                return
            }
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

        // Make sure blocked cookies are gone before the request leaves.
        if !CookieBlockRule.current.isEmpty {
            Task {
                await purgeBlockedCookies()
                decisionHandler(.allow)
            }
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        // A new document replaced the old DOM; its language is reported again after load.
        resetTranslation()
        pageLanguage = nil
        pendingHTTPSUpgrade = nil
        insecureBlockedURL = nil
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
        if let original = pendingHTTPSUpgrade {
            // The https:// attempt failed: ask before downgrading instead of showing a raw error.
            pendingHTTPSUpgrade = nil
            insecureBlockedURL = original
            return
        }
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

// MARK: - WKHTTPCookieStoreObserver

extension BrowserTab: WKHTTPCookieStoreObserver {
    func cookiesDidChange(in cookieStore: WKHTTPCookieStore) {
        Task { await purgeBlockedCookies() }
    }
}
