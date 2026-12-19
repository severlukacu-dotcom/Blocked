import Foundation

struct Policy: Equatable {
    static let all: [String] = {
        guard let file = Bundle.main.url(forResource: "domains", withExtension: "txt"),
              let text = try? String(contentsOf: file, encoding: .utf8) else { return [] }
        return text.split(whereSeparator: { $0.isNewline }).map(String.init)
    }()

    var selected = Set(all)
    var subdomains = false
    var zones: [String] { Self.all.filter { selected.contains($0) } }
    var configuration: [String: Any] {
        ["domains": zones, "includeSubdomains": subdomains]
    }

    init() {}
    init?(_ dict: [String: Any]?) {
        guard let names = dict?["domains"] as? [String],
              let include = dict?["includeSubdomains"] as? Bool,
              !names.isEmpty, Set(names).isSubset(of: Self.all) else { return nil }
        selected = Set(names)
        subdomains = include
    }

    func parent(of name: String) -> String? {
        guard subdomains else { return nil }
        return zones.first { name.hasSuffix("." + $0) }
    }
}
