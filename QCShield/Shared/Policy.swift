import Foundation

/// The app saves an explicit scope only after the user confirms the change.
struct Policy {
    static let title = "Block My iPhone"
    private static let groupID = "block-my-iphone.v2"
    static var configuration: [String: Any] {
        ["group": groupID, "includeSubdomains": true]
    }
    static func isCurrent(_ settings: [String: Any]?) -> Bool {
        settings?["group"] as? String == groupID &&
        settings?["includeSubdomains"] as? Bool == true
    }

    let zones: [String]
    let routes: [String]

    init?(_ config: [String: Any]?, rules: URL? = Bundle.main.url(forResource: "domains", withExtension: "txt")) {
        guard Self.isCurrent(config), let rules = rules,
              let text = try? String(contentsOf: rules, encoding: .utf8) else { return nil }
        let names = text.split(whereSeparator: { $0.isNewline }).map(String.init)
        guard names.count == 11, Set(names).count == names.count,
              names.allSatisfy({ name in
                  let labels = name.split(separator: ".", omittingEmptySubsequences: false)
                  return labels.count >= 2 && name == name.lowercased() &&
                      labels.allSatisfy { label in
                          (1...63).contains(label.count) && label.allSatisfy {
                              $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-")
                          }
                      }
              }) else { return nil }
        zones = names
        // Avoid overlapping iOS matchDomains entries. All children are covered
        // by their nearest listed ancestor. Never claim the default DNS route.
        routes = names.filter { name in
            !names.contains { name.hasSuffix("." + $0) }
        }
        guard !routes.isEmpty else { return nil }
    }

    // The wire parser normalizes the host and rejects embedded label separators.
    func blocks(_ host: String) -> Bool {
        routes.contains { host == $0 || host.hasSuffix("." + $0) }
    }
}

/// A session limit is passed at startup only, never written to VPN preferences.
enum SessionLimit: Int, CaseIterable, Identifiable {
    case unlimited = 0, quarterHour = 15, halfHour = 30, hour = 60
    static let option = "QCShieldSessionMinutes"
    var id: Int { rawValue }
    var label: String { self == .unlimited ? "Không hẹn giờ" : "\(rawValue) phút" }

    static func from(options: [String: NSObject]?) -> SessionLimit {
        let value = (options?[option] as? NSNumber)?.intValue ?? 0
        return SessionLimit(rawValue: value) ?? .unlimited
    }

    func deadline(from date: Date) -> Date? {
        self == .unlimited ? nil : date.addingTimeInterval(Double(rawValue * 60))
    }
}

/// Counters are scoped to one tunnel session. No history of hostnames is kept.
struct DNSStats: Codable {
    static let snapshot = Data("stats.v2".utf8)
    static let beginTest = Data("test.v2".utf8)
    var expiresAt: Date?
    func isExpired(at date: Date) -> Bool {
        guard let end = expiresAt else { return false }
        return date >= end
    }

    var blocked = 0
    var writeErrors = 0
    var testName: String?
    var testAnswered = false

    mutating func beginTest(in policy: Policy) {
        // A single-use name prevents the resolver cache from faking success.
        // The app also requires a matching packet response from this tunnel.
        testName = UUID().uuidString.lowercased() + "." + policy.routes[0]
        testAnswered = false
    }

    mutating func record(host: String, blocked didBlock: Bool, written: Bool) {
        guard written else { writeErrors += 1; return }
        guard didBlock else { return }
        if host == testName { testAnswered = true }
        else { blocked += 1 }
    }
}
