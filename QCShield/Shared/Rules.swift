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
    // Missing in 1.4 files. After migration, the name never determines permissions.
    enum Origin: String, Codable { case builtIn, personal }
    var origin: Origin? = .personal
    static let builtInName = "Block My iPhone"
    var isBuiltIn: Bool { origin == .builtIn }
    var visibleEntries: [DomainRule] { isBuiltIn ? [] : entries }
    func matches(_ query: String) -> Bool {
        query.isEmpty || name.localizedCaseInsensitiveContains(query) ||
            visibleEntries.contains { $0.host.localizedCaseInsensitiveContains(query) }
    }
    var selected: [String] { entries.filter(\.enabled).map(\.host) }
    static let symbols = ["folder.fill", "globe", "gamecontroller.fill", "briefcase.fill",
                          "moon.fill", "cart.fill", "play.rectangle.fill", "bubble.left.and.bubble.right.fill"]
}

struct RuleBook: Codable, Equatable {
    var groups: [BlockGroup]
    // Optional so pre-2.1 files decode with both filters off.
    private var savedFilters: FilterPreferences?
    init(groups: [BlockGroup]) { self.groups = groups }
    var privacy: FilterPreferences {
        get { savedFilters ?? FilterPreferences() }
        set { savedFilters = newValue == FilterPreferences() ? nil : newValue }
    }
    var builtIn: BlockGroup? { groups.first(where: \.isBuiltIn) }
    var personal: [BlockGroup] { groups.filter { !$0.isBuiltIn } }
    var addTarget: BlockGroup? { personal.first(where: \.enabled) ?? personal.first }
    var active: [String] {
        Array(Set(groups.filter(\.enabled).flatMap(\.selected)).union(privacy.active)).sorted()
    }
    var activeGroupCount: Int {
        groups.filter { $0.enabled && $0.entries.contains(where: \.enabled) }.count + privacy.enabled.count
    }
    static func defaults(file: URL? = Bundle.main.url(forResource: "domains", withExtension: "txt")) -> RuleBook {
        guard let file = file, let data = try? String(contentsOf: file, encoding: .utf8) else {
            return RuleBook(groups: [])
        }
        let names = DomainBatch(data).hosts
        guard names.count == 11 else { return RuleBook(groups: []) }
        return RuleBook(groups: [BlockGroup(name: BlockGroup.builtInName, symbol: "lock.shield.fill",
                                           entries: names.map { DomainRule(host: $0) }, origin: .builtIn)])
    }

    /// 1.4 used random IDs for all groups, including the original. Match its
    /// former title and bundled contents only for records with no origin tag.
    mutating func migrate(file: URL? = Bundle.main.url(forResource: "domains", withExtension: "txt")) {
        guard builtIn == nil, var preset = Self.defaults(file: file).builtIn else { return }
        let original = preset.entries.map(\.host)
        let hosts = Set(original)
        var custom: [BlockGroup] = []
        var selected = Set<String>()
        var found = false
        var extra: [DomainRule] = []
        var extraEnabled = false
        for var old in groups {
            let numberedCopy = old.name.hasPrefix("Dịch vụ Apple ") &&
                Int(old.name.dropFirst("Dịch vụ Apple ".count)) != nil &&
                old.symbol == "globe" && old.entries.map(\.host) == original
            let originalGroup = old.name == "Dịch vụ Apple" &&
                old.entries.contains { hosts.contains($0.host) } &&
                (old.symbol == "globe" || hosts.isSubset(of: Set(old.entries.map(\.host))))
            guard old.origin == nil && (originalGroup || numberedCopy) else {
                old.origin = .personal
                custom.append(old)
                continue
            }
            if !found { preset.id = old.id }
            found = true
            if old.enabled { selected.formUnion(old.selected.filter { hosts.contains($0) }) }
            if originalGroup {
                extra = old.entries.filter { !hosts.contains($0.host) }
                extraEnabled = old.enabled
            }
        }
        // Don't reactivate a previously deleted or switched-off group.
        preset.enabled = !selected.isEmpty
        if preset.enabled {
            for i in preset.entries.indices {
                preset.entries[i].enabled = selected.contains(preset.entries[i].host)
            }
        }
        if !extra.isEmpty {
            var title = "Tên miền bổ sung"
            var n = 2
            while custom.contains(where: { $0.name.caseInsensitiveCompare(title) == .orderedSame }) {
                title = "Tên miền bổ sung \(n)"
                n += 1
            }
            custom.append(BlockGroup(name: title, enabled: extraEnabled, entries: extra))
        }
        groups = [preset] + custom
    }

    mutating func setBuiltIn(_ enabled: Bool) {
        guard let index = groups.firstIndex(where: \.isBuiltIn) else { return }
        groups[index].enabled = enabled
        // Turning the new single switch on explicitly selects the entire preset.
        if enabled {
            for i in groups[index].entries.indices { groups[index].entries[i].enabled = true }
        }
    }

    @discardableResult
    mutating func editPersonal(_ id: UUID, _ edit: (inout BlockGroup) -> Void) -> Bool {
        guard let i = groups.firstIndex(where: { $0.id == id && !$0.isBuiltIn }) else { return false }
        var changed = groups[i]
        edit(&changed)
        guard !changed.isBuiltIn, changed.id == id else { return false }
        groups[i] = changed
        return true
    }

    mutating func removePersonal(_ id: UUID) {
        groups.removeAll { $0.id == id && !$0.isBuiltIn }
    }

    mutating func addPersonal(_ group: BlockGroup) {
        guard !group.isBuiltIn else { return }
        groups.insert(group, at: builtIn == nil ? 0 : 1)
    }

    func hasName(_ value: String, except: UUID? = nil) -> Bool {
        groups.contains { $0.id != except && $0.name.caseInsensitiveCompare(value) == .orderedSame }
    }

    func coverageLabel(for host: String, excluding: UUID? = nil) -> String? {
        let parents = Set(Hostname.ancestors(host))
        for group in groups where group.enabled {
            if let rule = group.entries.first(where: {
                $0.id != excluding && $0.enabled && ($0.host == host || parents.contains($0.host))
            }) { return group.isBuiltIn ? group.name : rule.host }
        }
        return privacy.match(host)?.title
    }

    func store(at url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }

    static func read(at url: URL) throws -> RuleBook {
        try JSONDecoder().decode(RuleBook.self, from: Data(contentsOf: url))
    }
}
