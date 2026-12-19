import Foundation

/// The VPN profile selects one fixed group. Only the tunnel uses its rules.
struct Policy {
    static let title = "Block My iPhone"
    private static let groupID = "block-my-iphone.v1"
    static var configuration: [String: Any] { ["group": groupID] }
    let zones: [String]

    init?(_ config: [String: Any]?, rules: URL? = Bundle.main.url(forResource: "domains", withExtension: "txt")) {
        guard let rules = rules,
              let text = try? String(contentsOf: rules, encoding: .utf8) else { return nil }
        let names = text.split(whereSeparator: { $0.isNewline }).map(String.init)
        guard names.count == 11, Set(names).count == 11,
              names.allSatisfy({ !$0.isEmpty && !$0.contains("*") && $0 == $0.lowercased() })
        else { return nil }

        // Accept a 1.0 profile only if its effective scope is unchanged.
        // Toggling on in the updated app always writes the new group ID.
        if config?["group"] as? String != Self.groupID {
            guard config?["group"] == nil,
                  let saved = config?["domains"] as? [String],
                  Set(saved) == Set(names),
                  config?["includeSubdomains"] as? Bool == false else { return nil }
        }
        zones = names
    }
}
