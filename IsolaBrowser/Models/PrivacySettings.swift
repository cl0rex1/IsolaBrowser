import Foundation
import Network
import SwiftUI

enum SearchEngine: String, CaseIterable, Identifiable, Codable {
    case duckDuckGo = "DuckDuckGo"
    case startpage = "Startpage"
    case brave = "Brave Search"
    case leta = "Mullvad Leta"
    case qwant = "Qwant"
    case ecosia = "Ecosia"
    case mojeek = "Mojeek"
    case kagi = "Kagi"
    case google = "Google"
    case bing = "Bing"
    case yandex = "Яндекс"
    case perplexity = "Perplexity"
    case custom = "Своя"

    static let customTemplateKey = "isola.customSearchTemplate"

    var id: String { rawValue }

    /// Short note shown in settings.
    var note: String {
        switch self {
        case .duckDuckGo, .startpage, .brave, .leta, .mojeek: return "Не следит"
        case .qwant: return "Европейский, не следит"
        case .ecosia: return "Сажает деревья"
        case .kagi: return "Платный, нужен вход"
        case .google, .bing, .yandex: return "Собирает данные"
        case .perplexity: return "Ответы ИИ"
        case .custom: return "Свой адрес с %s"
        }
    }

    /// `%s` marks where the encoded query goes.
    var searchURLTemplate: String {
        switch self {
        case .duckDuckGo: return "https://duckduckgo.com/?q=%s"
        case .startpage: return "https://www.startpage.com/sp/search?query=%s"
        case .brave: return "https://search.brave.com/search?q=%s"
        case .leta: return "https://leta.mullvad.net/search?q=%s"
        case .qwant: return "https://www.qwant.com/?q=%s"
        case .ecosia: return "https://www.ecosia.org/search?q=%s"
        case .mojeek: return "https://www.mojeek.com/search?q=%s"
        case .kagi: return "https://kagi.com/search?q=%s"
        case .google: return "https://www.google.com/search?q=%s"
        case .bing: return "https://www.bing.com/search?q=%s"
        case .yandex: return "https://yandex.ru/search/?text=%s"
        case .perplexity: return "https://www.perplexity.ai/search?q=%s"
        case .custom:
            let stored = UserDefaults.standard.string(forKey: Self.customTemplateKey) ?? ""
            return Self.isValidTemplate(stored) ? stored : SearchEngine.duckDuckGo.searchURLTemplate
        }
    }

    static func isValidTemplate(_ template: String) -> Bool {
        let t = template.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.contains("%s"),
              let url = URL(string: t.replacingOccurrences(of: "%s", with: "test")),
              let scheme = url.scheme?.lowercased() else { return false }
        return ["http", "https"].contains(scheme) && url.host != nil
    }

    /// Characters that must be escaped inside a query value (`&`, `+`, `=`… would break the URL).
    private static let queryValueAllowed: CharacterSet = {
        var set = CharacterSet.urlQueryAllowed
        set.remove(charactersIn: "&+=?#/")
        return set
    }()

    func makeSearchURL(for query: String) -> URL? {
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: Self.queryValueAllowed) else {
            return nil
        }
        return URL(string: searchURLTemplate.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "%s", with: encoded))
    }
}

enum TranslationEngine: String, CaseIterable, Identifiable {
    case google = "Google"
    case onDevice = "На устройстве"

    var id: String { rawValue }

    /// Private by default: on-device when the system supports it.
    static var defaultEngine: TranslationEngine { onDeviceAvailable ? .onDevice : .google }

    /// Apple's on-device Translation framework needs iOS 18.
    static var onDeviceAvailable: Bool {
        if #available(iOS 18.0, *) { return true }
        return false
    }
}

/// Target languages offered for page translation (Google codes; Apple accepts the same identifiers).
enum TranslationLanguages {
    static let codes = [
        "ru", "en", "uk", "be", "kk", "uz", "de", "fr", "es", "it", "pt", "pl",
        "tr", "ar", "he", "hi", "zh-CN", "ja", "ko", "vi", "id", "th"
    ]

    static func name(for code: String) -> String {
        let name = Locale.current.localizedString(forIdentifier: code) ?? code
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    /// Device language if we support it, otherwise English.
    static var deviceDefault: String {
        let preferred = Locale.preferredLanguages.first.map { String($0.prefix(2)) } ?? "en"
        if preferred == "zh" { return "zh-CN" }
        return codes.contains(preferred) ? preferred : "en"
    }
}

enum ProxyKind: String, CaseIterable, Identifiable {
    case https = "HTTPS (TLS)"
    case http = "HTTP"
    case socks5 = "SOCKS5"

    var id: String { rawValue }

    /// Plain HTTP / SOCKS5 send the proxy login unencrypted (sites themselves stay HTTPS).
    var encryptsProxyLogin: Bool { self == .https }
}

enum AppTheme: String, CaseIterable, Identifiable {
    case system = "Как в системе"
    case light = "Светлая"
    case dark = "Тёмная"

    var id: String { rawValue }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

/// Accent used by the toolbar's primary (+) button and progress bar.
enum AccentChoice: String, CaseIterable, Identifiable {
    case mono = "Графит"
    case profile = "Цвет профиля"
    case blue = "Синий"
    case violet = "Фиолетовый"
    case mint = "Мятный"
    case rose = "Розовый"
    case amber = "Янтарный"

    var id: String { rawValue }

    /// `nil` for `.profile`: caller falls back to the tab's own profile color.
    var color: Color? {
        switch self {
        case .mono: return .primary
        case .profile: return nil
        case .blue: return Color(red: 0.25, green: 0.52, blue: 1.00)
        case .violet: return Color(red: 0.58, green: 0.40, blue: 0.96)
        case .mint: return Color(red: 0.20, green: 0.74, blue: 0.54)
        case .rose: return Color(red: 0.94, green: 0.33, blue: 0.53)
        case .amber: return Color(red: 0.96, green: 0.56, blue: 0.20)
        }
    }
}

/// User-pinned start page shortcut. Only links the user adds are persisted (in UserDefaults).
struct QuickLink: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var url: String

    static let storageKey = "isola.quickLinks"

    static let defaults: [QuickLink] = [
        QuickLink(title: "DuckDuckGo", url: "https://duckduckgo.com"),
        QuickLink(title: "Википедия", url: "https://ru.wikipedia.org"),
        QuickLink(title: "GitHub", url: "https://github.com"),
        QuickLink(title: "Утечки", url: "https://browserleaks.com")
    ]

    /// Empty storage (first launch) → defaults; a stored "[]" stays empty.
    static func decode(_ raw: String) -> [QuickLink] {
        guard !raw.isEmpty,
              let data = raw.data(using: .utf8),
              let links = try? JSONDecoder().decode([QuickLink].self, from: data) else {
            return defaults
        }
        return links
    }

    static func encode(_ links: [QuickLink]) -> String {
        (try? JSONEncoder().encode(links)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
    }

    /// "github.com" → "https://github.com"; returns nil when the input isn't a web address.
    static func normalizedURL(_ input: String) -> String? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.rangeOfCharacter(from: .whitespaces) == nil else { return nil }
        let withScheme = trimmed.contains("://") ? trimmed : "https://" + trimmed
        guard let url = URL(string: withScheme),
              let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host, host.contains(".") || host == "localhost" else {
            return nil
        }
        return url.absoluteString
    }

    var host: String {
        let h = URL(string: url)?.host ?? url
        return h.hasPrefix("www.") ? String(h.dropFirst(4)) : h
    }

    /// Stable across launches (unlike `hashValue`), so a link keeps its color.
    var colorIndex: Int {
        host.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
    }
}

/// Stores ONLY lightweight user preferences (never browsing history, tabs, or URLs).
@MainActor
final class PrivacySettings: ObservableObject {
    @AppStorage("isola.searchEngine") var searchEngineRaw: String = SearchEngine.duckDuckGo.rawValue
    @AppStorage("isola.trackerBlockerEnabled") var trackerBlockerEnabled: Bool = true
    @AppStorage("isola.stripTrackingParameters") var stripTrackingParameters: Bool = true
    @AppStorage(CookieBlockRule.enabledKey) var cookieBlockEnabled: Bool = true
    @AppStorage(CookieBlockRule.storageKey) var cookieBlockRulesText: String = CookieBlockRule.defaultRulesText
    @AppStorage("isola.upgradeToHTTPS") var upgradeToHTTPS: Bool = true
    @AppStorage("isola.javascriptEnabled") var javascriptEnabled: Bool = true
    @AppStorage("isola.privacyShieldInSwitcher") var privacyShieldInSwitcher: Bool = true
    @AppStorage("isola.autoBurnOnBackground") var autoBurnOnBackground: Bool = false
    @AppStorage("isola.isolateBlankTargets") var isolateBlankTargets: Bool = true
    @AppStorage("isola.antiOverlayBypassEnabled") var antiOverlayBypassEnabled: Bool = true
    @AppStorage("isola.turboSpeedModeEnabled") var turboSpeedModeEnabled: Bool = true

    // Appearance
    @AppStorage("isola.theme") var themeRaw: String = AppTheme.system.rawValue
    @AppStorage("isola.accent") var accentRaw: String = AccentChoice.mono.rawValue

    // Translation
    @AppStorage("isola.translate.engine") var translationEngineRaw: String = TranslationEngine.defaultEngine.rawValue
    @AppStorage("isola.translate.target") var translationTarget: String = TranslationLanguages.deviceDefault
    @AppStorage("isola.translate.auto") var autoTranslate: Bool = false
    @AppStorage("isola.translate.offer") var offerTranslation: Bool = true
    @AppStorage(TranslationCache.persistKey) var rememberTranslations: Bool = true

    // Security
    @AppStorage("isola.httpsOnly") var httpsOnlyMode: Bool = true
    @AppStorage("isola.blockThirdPartyKeyboards") var blockThirdPartyKeyboards: Bool = true
    @AppStorage("isola.appLock") var appLockEnabled: Bool = false

    // Pages
    @AppStorage("isola.pageZoom") var pageZoomPercent: Int = 100
    @AppStorage("isola.alwaysDesktop") var alwaysDesktopMode: Bool = false

    // Browser proxy (iOS 17+). Password lives in the Keychain, never in UserDefaults.
    @AppStorage("isola.proxy.enabled") var proxyEnabled: Bool = false
    @AppStorage("isola.proxy.kind") var proxyKindRaw: String = ProxyKind.https.rawValue
    @AppStorage("isola.proxy.host") var proxyHost: String = ""
    @AppStorage("isola.proxy.port") var proxyPort: Int = 1080
    @AppStorage("isola.proxy.username") var proxyUsername: String = ""
    @AppStorage("isola.proxy.strict") var proxyStrict: Bool = true

    var translationEngine: TranslationEngine {
        let engine = TranslationEngine(rawValue: translationEngineRaw) ?? .google
        return engine == .onDevice && !TranslationEngine.onDeviceAvailable ? .google : engine
    }

    var proxyKind: ProxyKind { ProxyKind(rawValue: proxyKindRaw) ?? .https }

    var proxyPassword: String {
        get { Keychain.read(account: BrowserProxy.passwordAccount) ?? "" }
        set {
            objectWillChange.send()
            Keychain.write(newValue, account: BrowserProxy.passwordAccount)
        }
    }

    /// True when a usable proxy is configured and this iOS can apply it.
    var isProxyActive: Bool {
        guard proxyEnabled, #available(iOS 17.0, *) else { return false }
        return BrowserProxy.makeConfiguration(
            kind: proxyKind, host: proxyHost, port: proxyPort,
            username: proxyUsername, password: "", strict: proxyStrict
        ) != nil
    }

    /// Proxy list for a tab's data store; empty when the proxy is off or incomplete.
    @available(iOS 17.0, *)
    func proxyConfigurations() -> [ProxyConfiguration] {
        guard proxyEnabled,
              let configuration = BrowserProxy.makeConfiguration(
                kind: proxyKind, host: proxyHost, port: proxyPort,
                username: proxyUsername, password: proxyPassword, strict: proxyStrict
              ) else {
            return []
        }
        return [configuration]
    }

    var theme: AppTheme { AppTheme(rawValue: themeRaw) ?? .system }
    var accent: AccentChoice { AccentChoice(rawValue: accentRaw) ?? .mono }

    var searchEngine: SearchEngine {
        get { SearchEngine(rawValue: searchEngineRaw) ?? .duckDuckGo }
        set {
            objectWillChange.send()
            searchEngineRaw = newValue.rawValue
        }
    }
}

/// Cookies the browser deletes as soon as a site sets them (HttpOnly included: the native
/// cookie store sees every cookie). One rule per line: `name` for any site, `name@domain`
/// for one site and its subdomains. Lines starting with `#` are comments.
struct CookieBlockRule: Hashable {
    let name: String
    let domain: String?

    static let storageKey = "isola.cookieBlock.rules"
    static let enabledKey = "isola.cookieBlock.enabled"
    static let defaultRulesText = "first_visit_time\nfirst_visit_vod"

    static func parse(_ text: String) -> [CookieBlockRule] {
        text.split(whereSeparator: \.isNewline).compactMap { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { return nil }
            let parts = trimmed.split(separator: "@", maxSplits: 1).map {
                $0.trimmingCharacters(in: .whitespaces)
            }
            guard let name = parts.first, !name.isEmpty else { return nil }
            let domain = parts.count > 1
                ? parts[1].lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
                : nil
            return CookieBlockRule(name: name, domain: domain?.isEmpty == true ? nil : domain)
        }
    }

    /// Active rules, or none when blocking is switched off.
    static var current: [CookieBlockRule] {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: enabledKey) as? Bool ?? true else { return [] }
        return parse(defaults.string(forKey: storageKey) ?? defaultRulesText)
    }

    func matches(name cookieName: String, domain cookieDomain: String) -> Bool {
        guard cookieName == name else { return false }
        guard let domain else { return true }
        let host = cookieDomain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return host == domain || host.hasSuffix("." + domain)
    }

    /// Text line for this rule, used when the user blocks a cookie from the inspector.
    var line: String { domain.map { "\(name)@\($0)" } ?? name }
}

enum URLSanitizer {
    /// Known cross-site tracking query parameters stripped before requests leave a tab.
    private static let trackingParams: Set<String> = [
        "utm_source", "utm_medium", "utm_campaign", "utm_term", "utm_content", "utm_id",
        "fbclid", "gclid", "gbraid", "wbraid", "dclid", "msclkid",
        "yclid", "ymclid", "_openstat",
        "mc_cid", "mc_eid",
        "igshid", "igsh", "si",
        "ref_src", "ref_url", "spm", "vero_id", "oly_anon_id", "oly_enc_id"
    ]

    /// Removes tracking query parameters while keeping functional parameters intact.
    static func stripTrackingParameters(from url: URL) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let queryItems = components.queryItems,
              !queryItems.isEmpty else {
            return url
        }

        let filtered = queryItems.filter { item in
            let lower = item.name.lowercased()
            return !trackingParams.contains(lower) && !lower.hasPrefix("utm_")
        }

        if filtered.count == queryItems.count {
            return url
        }

        components.queryItems = filtered.isEmpty ? nil : filtered
        return components.url ?? url
    }

    /// Resolves user input from the address bar into either a direct URL or a search query.
    static func resolveInput(_ rawInput: String, searchEngine: SearchEngine, stripTrackers: Bool) -> URL? {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // Internal built-in diagnostic page
        if trimmed.lowercased() == IsolationTestPage.virtualURLString {
            return URL(string: IsolationTestPage.virtualURLString)
        }

        // Direct URL with explicit scheme
        if let explicitURL = URL(string: trimmed),
           let scheme = explicitURL.scheme?.lowercased(),
           ["http", "https", "isola"].contains(scheme),
           explicitURL.host != nil {
            return stripTrackers ? stripTrackingParameters(from: explicitURL) : explicitURL
        }

        // Looks like a domain / host (no spaces, contains a dot or localhost)
        let hasSpaces = trimmed.rangeOfCharacter(from: .whitespaces) != nil
        if !hasSpaces && (trimmed.contains(".") || trimmed.lowercased().hasPrefix("localhost")) {
            let scheme = trimmed.lowercased().hasPrefix("localhost") ? "http://" : "https://"
            if let candidate = URL(string: scheme + trimmed), candidate.host != nil {
                return stripTrackers ? stripTrackingParameters(from: candidate) : candidate
            }
        }

        return searchEngine.makeSearchURL(for: trimmed)
    }
}
