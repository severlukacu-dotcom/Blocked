import Foundation

/// The VPN receives a snapshot of enabled hostnames, never the group labels,
/// disabled entries, or the pasted input. Reject missing or empty scopes.
struct Policy {
    static let version = "qcshield-groups-v2"
    static func configuration(for domains: [String]) -> [String: Any] {
        ["schema": version, "domains": Array(Set(domains)).sorted(), "includeSubdomains": true]
    }
    static func isCurrent(_ settings: [String: Any]?) -> Bool {
        settings?["schema"] as? String == version &&
        settings?["includeSubdomains"] as? Bool == true
    }

    let zones: [String]
    let routes: [String]
    private let scope: Set<String>

    init?(_ config: [String: Any]?, rules: URL? = Bundle.main.url(forResource: "domains", withExtension: "txt")) {
        guard config?["includeSubdomains"] as? Bool == true else { return nil }
        let names: [String]
        if Self.isCurrent(config), let selected = config?["domains"] as? [String] {
            names = selected
        } else if config?["schema"] == nil, config?["group"] as? String == "block-my-iphone.v2",
                  config?["domains"] == nil, let rules = rules {
            // An old system VPN profile can still start the original list.
            names = RuleBook.defaults(file: rules).active
            guard names.count == 11 else { return nil }
        } else { return nil }
        guard !names.isEmpty, names.allSatisfy(Hostname.valid) else { return nil }
        let unique = Set(names)
        zones = unique.sorted()
        routes = unique.filter { !Hostname.ancestors($0).contains(where: unique.contains) }.sorted()
        guard !routes.isEmpty else { return nil }
        scope = Set(routes)
    }

    func blocks(_ host: String) -> Bool {
        scope.contains(host) || Hostname.ancestors(host).contains(where: scope.contains)
    }
}

/// Counters are scoped to one tunnel session. No history of hostnames is kept.
struct DNSStats: Codable {
    static let snapshot = Data("stats.v2".utf8)
    static let beginTest = Data("test.v2".utf8)
    var presetEnded = false
    var blocked = 0
    var writeErrors = 0
    var testName: String?
    var testAnswered = false

    mutating func beginTest(in policy: Policy) {
        // A single-use name prevents the resolver cache from faking success.
        // The app also requires a matching packet response from this tunnel.
        let zone = policy.routes.min(by: { $0.utf8.count < $1.utf8.count }) ?? policy.routes[0]
        let available = 252 - zone.utf8.count
        guard available >= 8 else { testName = nil; testAnswered = false; return }
        testName = String(UUID().uuidString.lowercased().prefix(min(8, available))) + "." + zone
        testAnswered = false
    }

    mutating func record(host: String, blocked didBlock: Bool, written: Bool) {
        guard written else { writeErrors += 1; return }
        guard didBlock else { return }
        if host == testName { testAnswered = true }
        else { blocked += 1 }
    }
}
