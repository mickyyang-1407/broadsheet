import Foundation
import WebKit

/// Native WebKit `WKContentRuleList` Ad & Tracker Blocker + Editorial Image Filter.
/// Blocks major global and Asia-Pacific/Taiwan news ad networks while preserving real newsroom photography.
public enum AdBlockerEngine {
    private static let ruleListIdentifier = "org.broadsheetnews.contentblocker.v1"

    /// Ad / tracker domains blocked at the WebKit network layer before any request leaves the device.
    public static let blockedHostPatterns: [String] = [
        "doubleclick\\.net",
        "googlesyndication\\.com",
        "googleadservices\\.com",
        "googletagservices\\.com",
        "googletagmanager\\.com",
        "pagead2\\.googlesyndication\\.com",
        "tpc\\.googlesyndication\\.com",
        "adservice\\.google\\.",
        "taboola\\.com",
        "outbrain\\.com",
        "criteo\\.com",
        "criteo\\.net",
        "pubmatic\\.com",
        "rubiconproject\\.com",
        "openx\\.net",
        "adnxs\\.com",
        "amazon-adsystem\\.com",
        "casalemedia\\.com",
        "adsrvr\\.org",
        "smartadserver\\.com",
        "sharethrough\\.com",
        "teads\\.tv",
        "mgid\\.com",
        "revcontent\\.com",
        // Asia-Pacific & Taiwan major news ad/native-rec networks
        "onead\\.com\\.tw",
        "tenmax\\.io",
        "popin\\.cc",
        "dable\\.io",
        "innity\\.com",
        "bridgewell\\.com",
        "scupio\\.com",
        "likr\\.com\\.tw",
        "avivid\\.com",
        "holmesmind\\.com",
        // Analytics & social tracking beacons
        "google-analytics\\.com",
        "scorecardresearch\\.com",
        "quantserve\\.com",
        "hotjar\\.com",
        "connect\\.facebook\\.net/signals",
        "bat\\.bing\\.com"
    ]

    /// Cosmetic CSS selector hiding ad containers, sticky video ads, and recommendation clutter in Web View.
    public static let cosmeticHideSelector: String = [
        "ins.adsbygoogle",
        "[id^='google_ads']",
        "[id*='div-gpt-ad']",
        "[class*='adsbygoogle']",
        "[class*='taboola']",
        "[id*='taboola']",
        "[class*='outbrain']",
        "[class*='dable']",
        "[id*='dable']",
        "[class*='popin']",
        "[id*='popin']",
        "[id*='onead']",
        "[class*='onead']",
        "[class*='ad-banner']",
        "[class*='ad-slot']",
        "[class*='ad-container']",
        "[class*='ad-wrapper']",
        "[class*='sponsored-content']",
        "[data-ad-slot]",
        "[data-google-query-id]",
        "iframe[src*='doubleclick']",
        "iframe[src*='googlesyndication']",
        "iframe[src*='taboola']",
        "iframe[src*='outbrain']",
        "iframe[src*='onead']"
    ].joined(separator: ", ")

    /// Generates Safari/WebKit JSON content-blocking rules.
    public static func contentBlockingJSON() -> String {
        var rules: [[String: Any]] = blockedHostPatterns.map { pattern in
            [
                "trigger": [
                    "url-filter": "https?://([^/]+\\.)?\(pattern)",
                    "load-type": ["third-party"]
                ],
                "action": [
                    "type": "block"
                ]
            ]
        }

        // Cosmetic element hiding on all news pages
        rules.append([
            "trigger": [
                "url-filter": ".*"
            ],
            "action": [
                "type": "css-display-none",
                "selector": cosmeticHideSelector
            ]
        ])

        guard let data = try? JSONSerialization.data(withJSONObject: rules, options: []),
              let json = String(data: data, encoding: .utf8) else {
            return "[]"
        }
        return json
    }

    /// Compiles (or loads cached) native `WKContentRuleList` asynchronously on MainActor.
    @MainActor
    public static func loadCompiledRuleList() async -> WKContentRuleList? {
        guard let store = WKContentRuleListStore.default() else { return nil }
        if let existing = try? await store.contentRuleList(forIdentifier: ruleListIdentifier) {
            return existing
        }
        let json = contentBlockingJSON()
        return try? await store.compileContentRuleList(forIdentifier: ruleListIdentifier, encodedContentRuleList: json)
    }

    /// Pure-Swift URL filter that rejects ad banners, trackers, avatars, icons, and generic logos
    /// while preserving genuine newsroom editorial photographs.
    public static func isAdOrJunkImageURL(_ urlString: String) -> Bool {
        let lower = urlString.lowercased()
        if RSSParser.isLikelyGenericLogoURL(lower) { return true }

        let adAndJunkHints = [
            "doubleclick", "googlesyndication", "googleadservices", "adservice",
            "taboola", "outbrain", "criteo", "amazon-adsystem", "onead", "tenmax",
            "popin.cc", "dable.io", "scupio", "innity", "bridgewell",
            "/ads/", "/ad/", "advert", "sponsor", "promo", "banner",
            "tracking", "beacon", "pixel", "blank.gif", "transparent.png",
            "avatar", "author-icon", "profile_pic", "badge", "sprite",
            "facebook.com/tr", "sb.scorecardresearch", "mc.yandex",
            "728x90", "300x250", "320x50", "160x600", "970x250", "970x90",
            ".svg"
        ]
        return adAndJunkHints.contains(where: { lower.contains($0) })
    }
}
