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

    func testTranslationURLWrapsPageAndSkipsNonWeb() throws {
        let page = try XCTUnwrap(URL(string: "https://example.com/a?b=1"))
        let url = try XCTUnwrap(BrowserTab.translationURL(for: page, targetLanguage: "ru"))
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(url.host, "translate.google.com")
        XCTAssertEqual(items.first { $0.name == "tl" }?.value, "ru")
        XCTAssertEqual(items.first { $0.name == "u" }?.value, page.absoluteString)
        XCTAssertNil(BrowserTab.translationURL(for: try XCTUnwrap(URL(string: "isola://isolation-test"))))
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
}
