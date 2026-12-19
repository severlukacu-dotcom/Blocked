import Foundation

/// This format only contains the user's groups. Never serialize a RuleBook or VPN settings here.
struct PersonalBackup: Identifiable {
    private struct Archive: Codable {
        let format: String
        let version: Int
        let groups: [BlockGroup]
    }
    enum Problem: LocalizedError {
        case empty, invalid, size, version
        var errorDescription: String? {
            switch self {
            case .empty: return "Chưa có nhóm cá nhân để sao lưu."
            case .size: return "Tệp vượt quá giới hạn 4 MB."
            case .invalid: return "Tệp không hợp lệ. Hãy chọn bản sao lưu JSON do QCShield tạo."
            case .version: return "Phiên bản tệp chưa được hỗ trợ. Hãy cập nhật QCShield."
            }
        }
    }
    static let limit = 4 * 1024 * 1024
    private static let format = "QCShield.personal"
    let id = UUID()
    let groups: [BlockGroup]

    static func export(_ book: RuleBook) throws -> Data {
        guard !book.personal.isEmpty else { throw Problem.empty }
        let archive = Archive(format: format, version: 1, groups: book.personal)
        let data = try JSONEncoder().encode(archive)
        // An exported file must be readable by this version.
        _ = try PersonalBackup(data)
        return data
    }

    init(_ data: Data) throws {
        guard data.count <= Self.limit else { throw Problem.size }
        guard let archive = try? JSONDecoder().decode(Archive.self, from: data),
              archive.format == Self.format else { throw Problem.invalid }
        guard archive.version == 1 else { throw Problem.version }
        guard !archive.groups.isEmpty, archive.groups.count <= 1000 else { throw Problem.invalid }
        var seen = Set<String>()
        var validated: [BlockGroup] = []
        for group in archive.groups {
            let name = group.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard group.origin == .personal, name == group.name, (1...60).contains(name.count),
                  name.rangeOfCharacter(from: .controlCharacters) == nil,
                  name.caseInsensitiveCompare(BlockGroup.builtInName) != .orderedSame,
                  seen.insert(name.folding(options: .caseInsensitive, locale: nil)).inserted,
                  BlockGroup.symbols.contains(group.symbol) else { throw Problem.invalid }
            var hosts = Set<String>()
            let rules = try group.entries.map { entry -> DomainRule in
                guard Hostname.valid(entry.host), hosts.insert(entry.host).inserted else { throw Problem.invalid }
                return DomainRule(host: entry.host, enabled: entry.enabled)
            }
            // IDs are local references. Do not accept IDs from another installation.
            validated.append(BlockGroup(name: name, symbol: group.symbol, enabled: group.enabled, entries: rules))
        }
        groups = validated
    }

    static func read(_ url: URL) throws -> PersonalBackup {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var bytes = Data()
        while let chunk = try file.read(upToCount: min(65536, limit + 1 - bytes.count)), !chunk.isEmpty {
            bytes.append(chunk)
            guard bytes.count <= limit else { throw Problem.size }
        }
        return try PersonalBackup(bytes)
    }

    func restore(into book: RuleBook, replacing: Bool) -> PersonalPlan {
        var result = PersonalPlan(groups: replacing ? [] : book.personal)
        for group in groups {
            if let i = result.groups.firstIndex(where: { $0.name.caseInsensitiveCompare(group.name) == .orderedSame }) {
                let existing = Set(result.groups[i].entries.map(\.host))
                let new = group.entries.filter { !existing.contains($0.host) }
                result.groups[i].entries.append(contentsOf: new)
                result.skipped += group.entries.count - new.count
                result.affected += new.count
            } else {
                result.groups.append(group)
                result.affected += group.entries.count
                result.addedGroups += 1
            }
        }
        return result
    }
}

enum BatchAction: String, CaseIterable {
    case move = "Chuyển", copy = "Sao chép", delete = "Xóa"
}

/// Construct a preview without mutating the stored lists. Apply the whole change in one write.
struct PersonalPlan {
    var groups: [BlockGroup]
    var affected = 0
    var skipped = 0
    var addedGroups = 0

    static func batch(in book: RuleBook, source: UUID, selection: Set<UUID>, action: BatchAction,
                      target: UUID?, newName: String) -> PersonalPlan? {
        var plan = PersonalPlan(groups: book.personal)
        guard let from = plan.groups.firstIndex(where: { $0.id == source }), !selection.isEmpty else { return nil }
        let rows = plan.groups[from].entries.filter { selection.contains($0.id) }
        guard rows.count == selection.count else { return nil }
        if action == .delete {
            plan.groups[from].entries.removeAll { selection.contains($0.id) }
            plan.affected = rows.count
            return plan
        }
        let to: Int
        if let target = target {
            guard target != source, let i = plan.groups.firstIndex(where: { $0.id == target }) else { return nil }
            to = i
        } else {
            let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard (1...60).contains(name.count), !book.hasName(name),
                  name.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
            to = plan.groups.count
            let enabled = plan.groups[from].enabled
            plan.groups.append(BlockGroup(name: name, enabled: enabled))
            plan.addedGroups = 1
        }
        let existing = Set(plan.groups[to].entries.map(\.host))
        let fresh = rows.filter { !existing.contains($0.host) }
        plan.skipped = rows.count - fresh.count
        plan.affected = fresh.count
        if action == .move {
            let moved = Set(fresh.map(\.id))
            plan.groups[from].entries.removeAll { moved.contains($0.id) }
            plan.groups[to].entries.append(contentsOf: fresh)
        } else {
            plan.groups[to].entries.append(contentsOf: fresh.map { DomainRule(host: $0.host, enabled: $0.enabled) })
        }
        return plan
    }
}

extension RuleBook {
    mutating func replacePersonal(_ replacement: [BlockGroup]) {
        guard replacement.allSatisfy({ !$0.isBuiltIn && $0.id != builtIn?.id }) else { return }
        groups = groups.filter(\.isBuiltIn) + replacement
    }
}

/// Never roll back a switch change on the protected group or persist deleted data in a backup.
struct PersonalHistory {
    private var snapshots: [[BlockGroup]] = []
    var last: [BlockGroup]? { snapshots.last }
    mutating func record(before: RuleBook, after: RuleBook) {
        guard before.personal != after.personal else { return }
        snapshots.append(before.personal)
        if snapshots.count > 10 { snapshots.removeFirst() }
    }
    mutating func consume() { _ = snapshots.popLast() }
}
