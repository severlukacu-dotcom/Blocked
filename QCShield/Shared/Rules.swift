import Foundation

enum Hostname {
    /// Accept pasted web URLs or plain domain names. Never persist a URL path,
    /// query, credentials, port, wildcard or address as a DNS rule.
    static func normalize(_ value: String) -> String? {
        var text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: { $0.isWhitespace || $0 == "\\" }) else { return nil }
        if text.hasPrefix("*.") { text.removeFirst(2) }
        let candidate = text.contains("://") ? text : "https://" + text
        guard let parts = URLComponents(string: candidate),
              let scheme = parts.scheme?.lowercased(), ["http", "https"].contains(scheme),
              parts.user == nil, parts.password == nil,
              (parts.port.map { (1...65535).contains($0) } ?? true),
              var host = parts.url?.host?.lowercased() else { return nil }
        if host.hasSuffix(".") { host.removeLast() }
        return valid(host) ? host : nil
    }

    static func valid(_ host: String) -> Bool {
        guard !host.isEmpty, host.utf8.count <= 253 else { return false }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, let last = labels.last,
              last.contains(where: { $0.isLetter }) else { return false }
        return labels.allSatisfy { part in
            (1...63).contains(part.utf8.count) && part.first != "-" && part.last != "-" &&
                part.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }
        }
    }

    static func ancestors(_ host: String) -> [String] {
        var result: [String] = []
        var rest = host[...]
        while let dot = rest.firstIndex(of: ".") {
            rest = rest[rest.index(after: dot)...]
            if rest.contains(".") { result.append(String(rest)) }
        }
        return result
    }
}

struct DomainBatch {
    private(set) var hosts: [String] = []
    private(set) var invalid: [Int] = []
    private(set) var repeated = 0
    init(_ text: String, excluding existing: Set<String> = []) {
        var unique = existing
        let items = text.components(separatedBy: CharacterSet.newlines.union(CharacterSet(charactersIn: ",;")))
        for (index, raw) in items.enumerated() {
            let entry = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if entry.isEmpty { continue }
            guard let name = Hostname.normalize(entry) else { invalid.append(index + 1); continue }
            if unique.insert(name).inserted { hosts.append(name) } else { repeated += 1 }
        }
    }
}

struct DomainRule: Codable, Identifiable, Equatable {
    var id = UUID()
    var host: String
    var enabled = true
}

struct BlockGroup: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var symbol: String = "folder.fill"
    var enabled = true
    var entries: [DomainRule] = []
    var selected: [String] { entries.filter(\.enabled).map(\.host) }
    static let symbols = ["folder.fill", "globe", "gamecontroller.fill", "briefcase.fill",
                          "moon.fill", "cart.fill", "play.rectangle.fill", "bubble.left.and.bubble.right.fill"]
}

struct RuleBook: Codable, Equatable {
    var groups: [BlockGroup]
    var active: [String] {
        Array(Set(groups.filter(\.enabled).flatMap(\.selected))).sorted()
    }
    var activeGroupCount: Int {
        groups.filter { $0.enabled && $0.entries.contains(where: \.enabled) }.count
    }
    static func defaults(file: URL? = Bundle.main.url(forResource: "domains", withExtension: "txt")) -> RuleBook {
        guard let file = file, let data = try? String(contentsOf: file, encoding: .utf8) else {
            return RuleBook(groups: [])
        }
        let names = DomainBatch(data).hosts
        return RuleBook(groups: [BlockGroup(name: "Dịch vụ Apple", symbol: "globe",
                                              entries: names.map { DomainRule(host: $0) })])
    }

    func hasName(_ value: String, except: UUID? = nil) -> Bool {
        groups.contains { $0.id != except && $0.name.caseInsensitiveCompare(value) == .orderedSame }
    }

    func coveringRule(for host: String, excluding: UUID? = nil) -> String? {
        let parents = Set(Hostname.ancestors(host))
        for group in groups where group.enabled {
            if let rule = group.entries.first(where: {
                $0.id != excluding && $0.enabled && ($0.host == host || parents.contains($0.host))
            }) { return rule.host }
        }
        return nil
    }

    func store(at url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }

    static func read(at url: URL) throws -> RuleBook {
        try JSONDecoder().decode(RuleBook.self, from: Data(contentsOf: url))
    }
}
