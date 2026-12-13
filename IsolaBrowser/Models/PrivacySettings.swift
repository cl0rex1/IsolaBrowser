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
