import Foundation
import Network
import Security

/// Routes every tab's traffic through a user-provided HTTP CONNECT or SOCKS5 proxy (iOS 17+).
///
/// A system-wide VPN (or Cloudflare WARP) needs the Network Extension entitlement, which apps
/// installed through SideStore can't get. A per-data-store proxy needs no entitlement.
enum BrowserProxy {
    static let passwordAccount = "isola.proxy.password"

    /// Returns nil when host or port is invalid.
    @available(iOS 17.0, *)
    static func makeConfiguration(
        kind: ProxyKind,
        host: String,
        port: Int,
        username: String,
        password: String,
        strict: Bool
    ) -> ProxyConfiguration? {
        let trimmedHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedHost.isEmpty,
              !trimmedHost.contains(" "),
              let rawPort = UInt16(exactly: port), rawPort > 0,
              let nwPort = NWEndpoint.Port(rawValue: rawPort) else {
            return nil
        }
        let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(trimmedHost), port: nwPort)

        var configuration: ProxyConfiguration
        switch kind {
        case .https:
            // TLS to the proxy itself: the login and CONNECT targets are encrypted too.
            configuration = ProxyConfiguration(httpCONNECTProxy: endpoint, tlsOptions: NWProtocolTLS.Options())
        case .http:
            configuration = ProxyConfiguration(httpCONNECTProxy: endpoint, tlsOptions: nil)
        case .socks5:
            configuration = ProxyConfiguration(socksv5Proxy: endpoint)
        }

        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        if !user.isEmpty {
            configuration.applyCredential(username: user, password: password)
        }
        // Kill switch: when strict, a dead proxy blocks pages instead of leaking the real IP.
        configuration.allowFailover = !strict
        return configuration
    }
}

/// Minimal generic-password Keychain wrapper (this device only, after first unlock).
enum Keychain {
    private static let service = "com.isola.browser"

    static func read(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    static func write(_ value: String, account: String) {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(base as CFDictionary)
        guard !value.isEmpty else { return }
        var attributes = base
        attributes[kSecValueData as String] = Data(value.utf8)
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(attributes as CFDictionary, nil)
    }
}
