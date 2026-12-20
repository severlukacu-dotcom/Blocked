import Foundation

/// Bundled DNS suffixes only. No downloads, script rules or wildcard matching.
/// Keep the two lists disjoint and free of nested zones so each switch is independent.
enum PrivacyFilter: String, CaseIterable, Codable, Identifiable {
    case ads, tracking
    var id: Self { self }
    var title: String { self == .ads ? "Chặn quảng cáo" : "Chống theo dõi" }
    var shortName: String { self == .ads ? "Quảng cáo" : "Theo dõi" }
    var icon: String { self == .ads ? "megaphone.fill" : "eye.slash.fill" }
    var hosts: [String] { self == .ads ? Self.adHosts : Self.trackingHosts }

    private static let adHosts = [
        // Vietnamese publishers and ad delivery services
        "ad.zing.vn", "adp.vnecdn.net", "adnetwork.admicro.vn", "adx.admicro.vn",
        "admicro1.vcmedia.vn", "ads.thanhnien.vn", "ads.vtc.vn", "ads.zaloapp.com",
        "ads.zascdn.me", "ads.zdn.vn", "adtima-static.zadn.vn", "adtima-media.zadn.vn",
        "adtima-video.zadn.vn", "adtimaserver.vn", "ads-cdn.fptplay.net", "eclick.vn",
        "delivery.yomedia.vn", "qc.coccoc.com", "vads.net.vn", "adservice.google.com.vn",
        // Mobile ad delivery
        "ads.unity3d.com", "unityads.unity3d.com", "applovin.com", "applvn.com",
        "applovinmediation.com", "vungle.com", "vungle.io", "supersonicads.com",
        "ads.inmobi.com", "inmobicdn.net", "chartboost.com", "adcolony.com",
        "ads.msn.com", "startappservice.com", "mintegral.net", "mobvista.com",
        "admob.com", "ads.tiktok.com", "an.facebook.com", "ads.yahoo.com",
        // Display, video and native advertising
        "doubleclick.net", "googlesyndication.com", "googleadservices.com", "googletagservices.com",
        "adservice.google.com", "pagead2.google.com", "amazon-adsystem.com", "adnxs.com",
        "adnxs-simple.com", "adform.net", "criteo.net", "criteo.com",
        "pubmatic.com", "rubiconproject.com", "openx.net", "casalemedia.com",
        "adsrvr.org", "bidswitch.net", "smartadserver.com", "adroll.com",
        "indexww.com", "media.net", "moatads.com", "taboola.com",
        "outbrain.com", "mgid.com", "teads.tv", "adzerk.net",
        "ad-delivery.net", "adsafeprotected.com", "yieldmo.com", "sharethrough.com",
        "3lift.com", "lijit.com", "serving-sys.com", "advertising.com",
        "spotxchange.com", "stickyadstv.com", "smaato.net", "contextweb.com"
    ].sorted()

    private static let trackingHosts = [
        "google-analytics.com", "analytics.google.com", "app-measurement.com", "analytics.tiktok.com",
        "bat.bing.com", "pixel.quantserve.com", "sb.scorecardresearch.com", "stats.wp.com",
        "api.mixpanel.com", "api-js.mixpanel.com", "api.amplitude.com", "api2.amplitude.com",
        "api.segment.io", "track.hubspot.com", "static.hotjar.com", "script.hotjar.com",
        "clarity.ms", "analytics.vnncdn.net", "analytics.zapps.vn", "logging.admicro.vn"
    ].sorted()

    private static let index = Dictionary(uniqueKeysWithValues:
        allCases.flatMap { kind in kind.hosts.map { ($0, kind) } })

    static func category(_ zone: String) -> PrivacyFilter? { index[zone] }

    static func match(_ host: String, in selected: Set<String>) -> PrivacyFilter? {
        guard !selected.isEmpty else { return nil }
        if selected.contains(host) { return index[host] }
        for parent in Hostname.ancestors(host) where selected.contains(parent) {
            if let kind = index[parent] { return kind }
        }
        return nil
    }
}

struct FilterPreferences: Codable, Equatable {
    var enabled = Set<PrivacyFilter>()
    private(set) var excluded = Set<String>()

    func selected(_ kind: PrivacyFilter) -> [String] {
        kind.hosts.filter { !excluded.contains($0) }
    }
    var active: [String] { enabled.flatMap { selected($0) }.sorted() }
    func match(_ host: String) -> PrivacyFilter? {
        guard !enabled.isEmpty else { return nil }
        for zone in [host] + Hostname.ancestors(host) where !excluded.contains(zone) {
            if let kind = PrivacyFilter.category(zone), enabled.contains(kind) { return kind }
        }
        return nil
    }

    mutating func set(_ kind: PrivacyFilter, enabled value: Bool) {
        if value { enabled.insert(kind) } else { enabled.remove(kind) }
    }

    mutating func set(_ host: String, in kind: PrivacyFilter, blocked: Bool) {
        guard kind.hosts.contains(host) else { return }
        if blocked { excluded.remove(host) }
        else if selected(kind).count > 1 { excluded.insert(host) }
    }

    mutating func restore(_ kind: PrivacyFilter) {
        excluded.subtract(kind.hosts)
    }
}
