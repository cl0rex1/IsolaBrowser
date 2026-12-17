import Foundation
import WebKit

/// Compiles native WebKit Content Blocker rules (`WKContentRuleList`) to block common
/// third-party trackers, analytics, and ad-tech scripts at WebKit's engine level.
@MainActor
final class TrackerBlocker: ObservableObject {
    @Published private(set) var compiledRuleList: WKContentRuleList?

    private let ruleIdentifier = "com.isola.browser.trackerblocker.v3"

    func compileIfNeeded() async -> WKContentRuleList? {
        if let existing = compiledRuleList {
            return existing
        }

        guard let store = WKContentRuleListStore.default() else {
            return nil
        }

        // Fast-path: load previously compiled bytecode if available.
        let cached: WKContentRuleList? = await withCheckedContinuation { continuation in
            store.lookUpContentRuleList(forIdentifier: ruleIdentifier) { list, _ in
                continuation.resume(returning: list)
            }
        }
        if let cached {
            self.compiledRuleList = cached
            return cached
        }

        // Compile fresh WebKit content blocking rules from built-in tracker list.
        let compiled: WKContentRuleList? = await withCheckedContinuation { continuation in
            store.compileContentRuleList(
                forIdentifier: ruleIdentifier,
                encodedContentRuleList: Self.trackerRulesJSON
            ) { list, _ in
                continuation.resume(returning: list)
            }
        }
        self.compiledRuleList = compiled
        return compiled
    }

    private static let trackerDomains: [String] = [
        "doubleclick.net",
        "googlesyndication.com",
        "googleadservices.com",
        "google-analytics.com",
        "googletagmanager.com",
        "googletagservices.com",
        "adservice.google.com",
        "connect.facebook.net",
        "pixel.facebook.com",
        "analytics.tiktok.com",
        "ads.twitter.com",
        "analytics.twitter.com",
        "mc.yandex.ru",
        "an.yandex.ru",
        "top-fwz1.mail.ru",
        "counter.yadro.ru",
        "hotjar.com",
        "static.hotjar.com",
        "fullstory.com",
        "mixpanel.com",
        "cdn.mxpnl.com",
        "segment.io",
        "cdn.segment.com",
        "amplitude.com",
        "api.amplitude.com",
        "clarity.ms",
        "bat.bing.com",
        "criteo.com",
        "criteo.net",
        "outbrain.com",
        "taboola.com",
        "scorecardresearch.com",
        "quantserve.com",
        "adnxs.com",
        "rubiconproject.com",
        "pubmatic.com",
        "openx.net",
        "amazon-adsystem.com",
        "branch.io",
        "app.link",
        "adjust.com",
        "appsflyer.com",
        "sentry.io",
        "bugsnag.com",
        "newrelic.com",
        "nr-data.net",
        // Heavy video-ad / popunder / redirect networks that slow down streaming pages
        "imasdk.googleapis.com",
        "pagead2.googlesyndication.com",
        "popads.net",
        "popcash.net",
        "propellerads.com",
        "exoclick.com",
        "exosrv.com",
        "realsrv.com",
        "juicyads.com",
        "trafficjunky.net",
        "trafficfactory.biz",
        "adsterra.com",
        "highperformanceformat.com",
        "effectivegatecpm.com",
        "histats.com",
        "statcounter.com",
        "mgid.com",
        "revcontent.com",
        "zedo.com",
        "onclickmax.com",
        "acscdn.com",
        // Ad exchanges, data brokers, session recorders and mobile attribution SDKs
        "adform.net",
        "adition.com",
        "adroll.com",
        "advertising.com",
        "adsrvr.org",
        "agkn.com",
        "bidswitch.net",
        "bluekai.com",
        "casalemedia.com",
        "contextweb.com",
        "crwdcntrl.net",
        "demdex.net",
        "omtrdc.net",
        "everesttech.net",
        "eyeota.net",
        "gumgum.com",
        "indexww.com",
        "krxd.net",
        "lijit.com",
        "mathtag.com",
        "media.net",
        "moatads.com",
        "mookie1.com",
        "rlcdn.com",
        "rfihub.com",
        "sharethrough.com",
        "smartadserver.com",
        "spotxchange.com",
        "teads.tv",
        "tapad.com",
        "tidaltv.com",
        "turn.com",
        "yieldmo.com",
        "3lift.com",
        "33across.com",
        "sonobi.com",
        "serving-sys.com",
        "flashtalking.com",
        "innovid.com",
        "zemanta.com",
        "sizmek.com",
        "ads.linkedin.com",
        "px.ads.linkedin.com",
        "snap.licdn.com",
        "analytics.pinterest.com",
        "ct.pinterest.com",
        "sc-static.net",
        "tr.snapchat.com",
        "ads.reddit.com",
        "alb.reddit.com",
        "ads.yahoo.com",
        "analytics.yahoo.com",
        "static.ads-twitter.com",
        "heapanalytics.com",
        "cdn.heapanalytics.com",
        "logrocket.com",
        "cdn.logrocket.io",
        "mouseflow.com",
        "crazyegg.com",
        "luckyorange.com",
        "inspectlet.com",
        "smartlook.com",
        "optimizely.com",
        "kissmetrics.com",
        "chartbeat.com",
        "parsely.com",
        "quantcount.com",
        "comscore.com",
        "nielsen.com",
        "imrworldwide.com",
        "kochava.com",
        "singular.net",
        "onesignal.com",
        "pushwoosh.com",
        "braze.com",
        "appboy.com",
        "iterable.com",
        "adcolony.com",
        "applovin.com",
        "unityads.unity3d.com",
        "vungle.com",
        "inmobi.com",
        "chartboost.com",
        "ironsrc.com",
        "mopub.com",
        "yandexadexchange.net",
        "ads.vk.com",
        "top.mail.ru",
        "ad.mail.ru",
        "tns-counter.ru",
        "adriver.ru",
        "adfox.ru",
        "admitad.com",
        "adsniper.ru",
        "cityadspix.com"
    ]

    private static var trackerRulesJSON: String {
        let rules: [[String: Any]] = trackerDomains.map { domain in
            let escapedDomain = domain.replacingOccurrences(of: ".", with: "\\.")
            return [
                "trigger": [
                    "url-filter": "^https?://([a-z0-9-]+\\.)*\(escapedDomain)/",
                    "load-type": ["third-party"]
                ],
                "action": [
                    "type": "block"
                ]
            ]
        }

        guard let data = try? JSONSerialization.data(withJSONObject: rules, options: []),
              let json = String(data: data, encoding: .utf8) else {
            return "[]"
        }
        return json
    }
}
