import Foundation
import WebKit

/// Ad/tracker blocking for the embed web views.
///
/// The Electron app cancels these hosts in `onBeforeRequest`; the native
/// equivalent is a compiled `WKContentRuleList` (the same engine Safari uses).
/// The list is intentionally conservative: ads, popunders and analytics only,
/// so player scripts are not broken.
@MainActor
final class AdBlocker {
    static let shared = AdBlocker()

    private var cachedList: WKContentRuleList?
    private var compileTask: Task<WKContentRuleList?, Never>?

    func contentRuleList() async -> WKContentRuleList? {
        if let cachedList { return cachedList }
        if let compileTask { return await compileTask.value }

        let task = Task { @MainActor in await Self.loadOrCompile() }
        compileTask = task

        let list = await task.value
        cachedList = list
        compileTask = nil
        return list
    }

    private static func loadOrCompile() async -> WKContentRuleList? {
        let identifier = "AnyStreamAdBlock-v1"
        guard let store = WKContentRuleListStore.default() else { return nil }

        if let existing = await lookup(identifier: identifier, store: store) {
            return existing
        }
        return await compile(identifier: identifier, store: store)
    }

    private static func lookup(
        identifier: String,
        store: WKContentRuleListStore
    ) async -> WKContentRuleList? {
        await withCheckedContinuation { continuation in
            store.lookUpContentRuleList(forIdentifier: identifier) { list, _ in
                continuation.resume(returning: list)
            }
        }
    }

    private static func compile(
        identifier: String,
        store: WKContentRuleListStore
    ) async -> WKContentRuleList? {
        guard let encoded = rulesJSON() else { return nil }
        return await withCheckedContinuation { continuation in
            store.compileContentRuleList(
                forIdentifier: identifier,
                encodedContentRuleList: encoded
            ) { list, error in
                if let error {
                    NSLog("[AnyStream] adblock compile failed: \(error.localizedDescription)")
                }
                continuation.resume(returning: list)
            }
        }
    }

    private static func rulesJSON() -> String? {
        let rules: [[String: Any]] = blockedDomains.map { domain in
            [
                "trigger": [
                    "url-filter": ".*",
                    "if-domain": ["*\(domain)"],
                ],
                "action": ["type": "block"],
            ]
        }
        guard let data = try? JSONSerialization.data(withJSONObject: rules),
              let string = String(data: data, encoding: .utf8) else {
            return nil
        }
        return string
    }

    /// Mirror of the high-signal entries in the Electron blocklist.
    private static let blockedDomains: [String] = [
        // Ad networks
        "doubleclick.net",
        "googlesyndication.com",
        "googleadservices.com",
        "adservice.google.com",
        "pagead2.googlesyndication.com",
        "partner.googleadservices.com",
        "adnxs.com",
        "adsrvr.org",
        "advertising.com",
        "adform.net",
        "adroll.com",
        "bidswitch.net",
        "casalemedia.com",
        "contextweb.com",
        "criteo.com",
        "criteo.net",
        "demdex.net",
        "emxdgt.com",
        "exelator.com",
        "eyeota.net",
        "google-analytics.com",
        "googletagmanager.com",
        "googletagservices.com",
        "hotjar.com",
        "indexww.com",
        "inmobi.com",
        "lijit.com",
        "mathtag.com",
        "media.net",
        "moatads.com",
        "mookie1.com",
        "openx.net",
        "outbrain.com",
        "pubmatic.com",
        "quantserve.com",
        "rubiconproject.com",
        "scorecardresearch.com",
        "sharethrough.com",
        "smaato.net",
        "smartadserver.com",
        "spotxchange.com",
        "taboola.com",
        "teads.tv",
        "tremorhub.com",
        "turn.com",
        "zedo.com",
        // Popunder / redirect networks
        "popads.net",
        "popcash.net",
        "propellerads.com",
        "propellerpops.com",
        "onclickads.net",
        "onclckds.com",
        "clickadu.com",
        "hilltopads.net",
        "juicyads.com",
        "exoclick.com",
        "trafficjunky.com",
        "adsterra.com",
        "adcash.com",
        "clickaine.com",
        "mgid.com",
        "revcontent.com",
        // Trackers / telemetry commonly seen on embed hosts
        "cloudflareinsights.com",
        "sentry.io",
        "bugsnag.com",
        "newrelic.com",
        "nr-data.net",
        "mixpanel.com",
        "segment.io",
        "amplitude.com",
        "fullstory.com",
        "mouseflow.com",
        "clarity.ms",
        // Crypto miners occasionally bundled with sketchy players
        "coinhive.com",
        "coin-hive.com",
        "cryptoloot.pro",
        "webminepool.com",
        "minero.cc",
    ]
}
