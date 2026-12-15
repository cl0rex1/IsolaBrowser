import Foundation
import SwiftUI

enum SearchEngine: String, CaseIterable, Identifiable, Codable {
    case duckDuckGo = "DuckDuckGo"
    case startpage = "Startpage"
    case brave = "Brave Search"
    case kagi = "Kagi"
    case google = "Google"

    var id: String { rawValue }

    var searchURLTemplate: String {
        switch self {
        case .duckDuckGo:
            return "https://duckduckgo.com/?q=%@"
        case .startpage:
            return "https://www.startpage.com/sp/search?query=%@"
        case .brave:
            return "https://search.brave.com/search?q=%@"
        case .kagi:
            return "https://kagi.com/search?q=%@"
        case .google:
            return "https://www.google.com/search?q=%@"
        }
    }

    var homeURL: URL {
        switch self {
        case .duckDuckGo: return URL(string: "https://duckduckgo.com")!
        case .startpage: return URL(string: "https://www.startpage.com")!
        case .brave: return URL(string: "https://search.brave.com")!
        case .kagi: return URL(string: "https://kagi.com")!
        case .google: return URL(string: "https://www.google.com")!
        }
    }

    func makeSearchURL(for query: String) -> URL? {
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
            return nil
        }
        return URL(string: String(format: searchURLTemplate, encoded))
    }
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
