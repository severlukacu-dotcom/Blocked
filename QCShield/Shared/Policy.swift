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
    private let privacyZones: Set<String>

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
        privacyZones = Set(config?["privacyZones"] as? [String] ?? []).intersection(unique)
    }

    func category(for host: String) -> PrivacyFilter? {
        PrivacyFilter.match(host, in: privacyZones)
    }

    func withoutPreset(_ personal: [String]) -> Policy? {
        var config = Self.configuration(for: personal)
        config["privacyZones"] = Array(privacyZones)
        return Policy(config)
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
    var waitingForKey = false
    var blocked = 0
    var ads = 0
    var tracking = 0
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

    mutating func record(host: String, blocked didBlock: Bool, written: Bool, category: PrivacyFilter? = nil) {
        guard written else { writeErrors += 1; return }
        guard didBlock else { return }
        if host == testName { testAnswered = true }
        else {
            blocked += 1
            if category == .ads { ads += 1 }
            if category == .tracking { tracking += 1 }
        }
    }
}

// Keep the same wire commands as 1.9. Accept older replies that predate the
// status flags, but never turn a missing or damaged count into a real zero.
extension DNSStats {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        blocked = try values.decode(Int.self, forKey: .blocked)
        writeErrors = try values.decodeIfPresent(Int.self, forKey: .writeErrors) ?? 0
        ads = try values.decodeIfPresent(Int.self, forKey: .ads) ?? 0
        tracking = try values.decodeIfPresent(Int.self, forKey: .tracking) ?? 0
        guard blocked >= 0, writeErrors >= 0, ads >= 0, tracking >= 0,
              ads <= blocked, tracking <= blocked - ads else {
            throw DecodingError.dataCorruptedError(forKey: .blocked, in: values, debugDescription: "Invalid DNS counts")
        }
        presetEnded = try values.decodeIfPresent(Bool.self, forKey: .presetEnded) ?? false
        waitingForKey = try values.decodeIfPresent(Bool.self, forKey: .waitingForKey) ?? false
        testName = try values.decodeIfPresent(String.self, forKey: .testName)
        testAnswered = try values.decodeIfPresent(Bool.self, forKey: .testAnswered) ?? false
    }

    mutating func reply(to command: Data, policy: Policy?) -> Data? {
        if command == Self.beginTest {
            guard let policy = policy else { return nil }
            beginTest(in: policy)
        } else if command != Self.snapshot {
            return nil
        }
        return try? JSONEncoder().encode(self)
    }
}

/// Only a reply for the current ticket can publish a snapshot. The ticket
/// survives replacement of the system's connection wrapper, not a new VPN run.
struct CounterReadings {
    private(set) var value: DNSStats?
    private(set) var pending: UUID?
    private(set) var failures = 0
    private(set) var updated: Date?

    mutating func begin() -> UUID {
        let ticket = UUID()
        pending = ticket
        return ticket
    }

    mutating func invalidate() { pending = nil }

    @discardableResult
    mutating func accept(_ data: Data?, ticket: UUID) -> Bool {
        guard pending == ticket else { return false }
        pending = nil
        guard let data = data, data.count <= 4096,
              let stats = try? JSONDecoder().decode(DNSStats.self, from: data) else {
            failures += 1
            return false
        }
        value = stats
        updated = Date()
        failures = 0
        return true
    }
}
