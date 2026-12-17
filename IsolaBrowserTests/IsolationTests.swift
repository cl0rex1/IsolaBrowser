import XCTest
import WebKit
@testable import IsolaBrowser

@MainActor
final class IsolationTests: XCTestCase {

    func testEveryTabGetsUniqueNonPersistentDataStore() {
        let settings = PrivacySettings()
        let tab1 = BrowserTab(settings: settings)
        let tab2 = BrowserTab(settings: settings)
        let tab3 = BrowserTab(settings: settings)

        XCTAssertFalse(tab1.dataStore.isPersistent, "Tab 1 must use a RAM-only nonPersistent data store")
        XCTAssertFalse(tab2.dataStore.isPersistent, "Tab 2 must use a RAM-only nonPersistent data store")
        XCTAssertFalse(tab3.dataStore.isPersistent, "Tab 3 must use a RAM-only nonPersistent data store")

        XCTAssertTrue(tab1.dataStore !== tab2.dataStore, "Tab 1 and Tab 2 must NOT share a WKWebsiteDataStore")
        XCTAssertTrue(tab2.dataStore !== tab3.dataStore, "Tab 2 and Tab 3 must NOT share a WKWebsiteDataStore")
        XCTAssertTrue(tab1.dataStore !== tab3.dataStore, "Tab 1 and Tab 3 must NOT share a WKWebsiteDataStore")

        XCTAssertTrue(tab1.webView.configuration.websiteDataStore === tab1.dataStore)
        XCTAssertTrue(tab2.webView.configuration.websiteDataStore === tab2.dataStore)

        tab1.destroy()
        tab2.destroy()
        tab3.destroy()
    }

    func testCookiesDoNotLeakBetweenTabs() async throws {
        let settings = PrivacySettings()
        let tabA = BrowserTab(settings: settings)
        let tabB = BrowserTab(settings: settings)

        let cookie = try XCTUnwrap(HTTPCookie(properties: [
            .domain: "example.com",
            .path: "/",
            .name: "session_id",
            .value: "secret-from-tab-A",
            .secure: "TRUE"
        ]))

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            tabA.dataStore.httpCookieStore.setCookie(cookie) {
                continuation.resume()
            }
        }

        let cookiesA = await tabA.fetchAllCookies()
        let cookiesB = await tabB.fetchAllCookies()

        XCTAssertTrue(cookiesA.contains(where: { $0.name == "session_id" && $0.value == "secret-from-tab-A" }))
        XCTAssertTrue(cookiesB.isEmpty, "Tab B must NOT see cookies stored in Tab A")

        tabA.destroy()
        tabB.destroy()
    }

    func testResetProfileReplacesDataStoreAndWebView() async {
        let settings = PrivacySettings()
        let tab = BrowserTab(settings: settings)

        let originalStore = tab.dataStore
        let originalWebView = tab.webView
        let originalCode = tab.profile.shortCode

        await tab.resetProfile(contentRuleList: nil)

        XCTAssertTrue(tab.dataStore !== originalStore, "Resetting profile must allocate a brand-new WKWebsiteDataStore")
        XCTAssertTrue(tab.webView !== originalWebView, "Resetting profile must create a brand-new WKWebView")
        XCTAssertFalse(tab.dataStore.isPersistent)
        XCTAssertNotEqual(tab.profile.shortCode, originalCode)

        tab.destroy()
    }

    func testBurnAllReplacesAllTabsWithFreshIsolatedProfile() {
        let manager = TabManager()
        let t1 = manager.activeTab!
        let t2 = manager.createIsolatedTab(activate: true)
        let oldIDs = Set([t1.id, t2.id])

        manager.burnAllTabs(silent: true)

        XCTAssertEqual(manager.tabs.count, 1)
        let survivor = manager.tabs[0]
        XCTAssertFalse(oldIDs.contains(survivor.id))
        XCTAssertFalse(survivor.dataStore.isPersistent)
    }

    func testOpenCurrentPageInNewIsolatedTabCreatesDistinctProfile() throws {
        let manager = TabManager()
        let url = try XCTUnwrap(URL(string: "https://example.com"))
        let firstTab = try XCTUnwrap(manager.activeTab)
        firstTab.load(url: url)

        manager.openCurrentPageInNewIsolatedTab()

        XCTAssertEqual(manager.tabs.count, 2)
        let secondTab = try XCTUnwrap(manager.activeTab)
        XCTAssertNotEqual(firstTab.id, secondTab.id)
        XCTAssertTrue(firstTab.dataStore !== secondTab.dataStore, "Duplicated page MUST use a brand-new isolated data store")
        XCTAssertEqual(secondTab.currentURL, url)
    }

    func testURLSanitizerStripsTrackingParameters() throws {
        let dirty = try XCTUnwrap(URL(string: "https://example.com/article?id=42&utm_source=twitter&fbclid=abc123&gclid=xyz"))
        let cleaned = URLSanitizer.stripTrackingParameters(from: dirty)
        XCTAssertEqual(cleaned.absoluteString, "https://example.com/article?id=42")
    }

    func testGoogleTranslateResponseParsing() {
        let batch = Data(#"[["Привет","en"],["Мир","en"]]"#.utf8)
        XCTAssertEqual(PageTranslator.parseBatchResponse(batch, expected: 2), ["Привет", "Мир"])

        let plain = Data(#"["Привет","Мир"]"#.utf8)
        XCTAssertEqual(PageTranslator.parseBatchResponse(plain, expected: 2), ["Привет", "Мир"])

        let singleWithLang = Data(#"["Привет","en"]"#.utf8)
        XCTAssertEqual(PageTranslator.parseBatchResponse(singleWithLang, expected: 1), ["Привет"])

        XCTAssertNil(PageTranslator.parseBatchResponse(batch, expected: 3), "Count mismatch must fall back")

        let single = Data(#"[[["Привет, ","Hello, ",null],["мир","world",null]],null,"en"]"#.utf8)
        XCTAssertEqual(PageTranslator.parseSingleResponse(single), "Привет, мир")

        XCTAssertEqual(PageTranslator.decodeEntities("Tom &amp; Jerry&#39;s"), "Tom & Jerry's")
    }

    func testLanguageDetection() {
        let english = "The quick brown fox jumps over the lazy dog while the weather stays calm and sunny today."
        XCTAssertEqual(PageTranslator.detectLanguage(sample: english, htmlLang: ""), "en")
        XCTAssertEqual(PageTranslator.detectLanguage(sample: "hi", htmlLang: "de-DE"), "de")
        XCTAssertNil(PageTranslator.detectLanguage(sample: "", htmlLang: ""))
        XCTAssertTrue(PageTranslator.isSameLanguage("zh-CN", "zh"))
    }

    func testSearchURLEncodesReservedCharacters() throws {
        let url = try XCTUnwrap(SearchEngine.duckDuckGo.makeSearchURL(for: "a&b c+d"))
        XCTAssertEqual(url.absoluteString, "https://duckduckgo.com/?q=a%26b%20c%2Bd")
        XCTAssertNotNil(SearchEngine.yandex.makeSearchURL(for: "погода"))
        XCTAssertTrue(SearchEngine.isValidTemplate("https://example.com/s?q=%s"))
        XCTAssertFalse(SearchEngine.isValidTemplate("https://example.com/s?q="))
        XCTAssertFalse(SearchEngine.isValidTemplate("javascript:alert(%s)"))
    }

    func testProxyConfigurationValidation() throws {
        guard #available(iOS 17.0, *) else { throw XCTSkip("Proxy needs iOS 17") }
        XCTAssertNotNil(BrowserProxy.makeConfiguration(kind: .socks5, host: "127.0.0.1", port: 1080, username: "", password: "", strict: true))
        XCTAssertNotNil(BrowserProxy.makeConfiguration(kind: .http, host: "proxy.example.com", port: 8080, username: "u", password: "p", strict: false))
        XCTAssertNil(BrowserProxy.makeConfiguration(kind: .socks5, host: "", port: 1080, username: "", password: "", strict: true))
        XCTAssertNil(BrowserProxy.makeConfiguration(kind: .socks5, host: "h.com", port: 0, username: "", password: "", strict: true))
        XCTAssertNil(BrowserProxy.makeConfiguration(kind: .socks5, host: "h.com", port: 70000, username: "", password: "", strict: true))
    }

    func testQuickLinksStorageAndNormalization() {
        XCTAssertEqual(QuickLink.decode(""), QuickLink.defaults, "First launch shows defaults")
        XCTAssertEqual(QuickLink.decode("[]"), [], "User may delete every link")
        let links = [QuickLink(title: "A", url: "https://a.com")]
        XCTAssertEqual(QuickLink.decode(QuickLink.encode(links)), links)

        XCTAssertEqual(QuickLink.normalizedURL(" github.com "), "https://github.com")
        XCTAssertEqual(QuickLink.normalizedURL("http://x.org/p"), "http://x.org/p")
        XCTAssertNil(QuickLink.normalizedURL("not a site"))
        XCTAssertNil(QuickLink.normalizedURL("javascript://alert.com"))
        XCTAssertNil(QuickLink.normalizedURL("hello"))
    }

    func testNativePlayerCookiesStaySameSite() {
        XCTAssertTrue(BrowserTab.isSameSite("video.cdn.example.com", "www.example.com"))
        XCTAssertTrue(BrowserTab.isSameSite("a.bbc.co.uk", "www.bbc.co.uk"))
        XCTAssertFalse(BrowserTab.isSameSite("evil.com", "bank.com"))
        XCTAssertFalse(BrowserTab.isSameSite("example.com.evil.net", "example.com"))
        XCTAssertFalse(BrowserTab.isSameSite("evil.co.uk", "bbc.co.uk"))
        XCTAssertFalse(BrowserTab.isSameSite("", "example.com"))
    }

    func testHTTPSOnlyUpgrade() {
        XCTAssertEqual(BrowserTab.httpsVersion(of: URL(string: "http://example.com:80/a?b=1")!)?.absoluteString, "https://example.com/a?b=1")
        XCTAssertEqual(BrowserTab.httpsVersion(of: URL(string: "http://example.com:8080/")!)?.absoluteString, "https://example.com:8080/")
        XCTAssertNil(BrowserTab.httpsVersion(of: URL(string: "https://example.com")!))
    }

    func testTranslationCacheLookupAndEviction() {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("cache-test-\(UUID().uuidString).json")
        let cache = TranslationCache(fileURL: file, limit: 2)
        cache.store([("Hello", "Привет"), ("World", "Мир")], target: "ru")
        XCTAssertEqual(cache.lookup("Hello", target: "ru"), "Привет")
        XCTAssertNil(cache.lookup("Hello", target: "de"), "Cache is per target language")
        cache.store([("Bye", "Пока")], target: "ru")
        XCTAssertNil(cache.lookup("Hello", target: "ru"), "Oldest entry evicted past the limit")
        XCTAssertEqual(cache.count, 2)
        cache.clear()
        XCTAssertEqual(cache.count, 0)
        XCTAssertNil(cache.lookup("Bye", target: "ru"))
    }

    func testCookieBlockRules() {
        let rules = CookieBlockRule.parse("first_visit_time\n  # comment\n\nfirst_visit_vod@.Example.com \nbad@")
        XCTAssertEqual(rules, [
            CookieBlockRule(name: "first_visit_time", domain: nil),
            CookieBlockRule(name: "first_visit_vod", domain: "example.com"),
            CookieBlockRule(name: "bad", domain: nil)
        ])
        XCTAssertTrue(rules[0].matches(name: "first_visit_time", domain: ".any.site"))
        XCTAssertFalse(rules[0].matches(name: "First_Visit_Time", domain: "any.site"), "Cookie names are case-sensitive")
        XCTAssertTrue(rules[1].matches(name: "first_visit_vod", domain: ".video.example.com"))
        XCTAssertFalse(rules[1].matches(name: "first_visit_vod", domain: "notexample.com"))
        XCTAssertEqual(rules[1].line, "first_visit_vod@example.com")
    }
}
