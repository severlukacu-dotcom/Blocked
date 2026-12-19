import Foundation

func testPersonalTools(_ initial: RuleBook) throws {
    let preset = initial.builtIn!
    let a = DomainRule(host: "a.example")
    let b = DomainRule(host: "b.example", enabled: false)
    let c = DomainRule(host: "c.example")
    let group = BlockGroup(name: "Video", symbol: "play.rectangle.fill", enabled: false, entries: [a,b,c])
    let other = BlockGroup(name: "Tin", entries: [DomainRule(host: "a.example", enabled: false)])
    var book = initial
    book.replacePersonal([group, other])
    let original = book
    func batch(_ action: BatchAction, from: UUID, to: UUID?, name: String = "") -> PersonalPlan? {
        PersonalPlan.batch(in: book, source: from, selection: [a.id,b.id], action: action, target: to, newName: name)
    }

    // Neither end of a transfer can be the built-in switch.
    for action in BatchAction.allCases {
        precondition(PersonalPlan.batch(in: book, source: preset.id, selection: [preset.entries[0].id],
                                        action: action, target: other.id, newName: "") == nil)
    }
    precondition(batch(.move, from: group.id, to: preset.id) == nil)
    precondition(batch(.copy, from: group.id, to: group.id) == nil)
    precondition(batch(.move, from: group.id, to: nil, name: " video ") == nil)
    precondition(batch(.copy, from: group.id, to: nil, name: " ") == nil)
    precondition(batch(.copy, from: group.id, to: nil, name: BlockGroup.builtInName) == nil)
    precondition(batch(.move, from: other.id, to: group.id) == nil)
    let move = batch(.move, from: group.id, to: other.id)!
    precondition(move.affected == 1 && move.skipped == 1)
    precondition(move.groups[0].entries == [a,c] && move.groups[1].entries == other.entries + [b])
    let copy = batch(.copy, from: group.id, to: other.id)!
    precondition(copy.groups[0] == group && copy.skipped == 1 && copy.affected == 1)
    let new = copy.groups[1].entries[1]
    precondition(new.id != b.id && new.host == b.host && !new.enabled)
    let created = batch(.move, from: group.id, to: nil, name: "  Nhóm riêng  ")!
    precondition(created.groups.last?.name == "Nhóm riêng" && created.addedGroups == 1)
    precondition(created.groups.last?.enabled == false && created.groups.last?.entries == [a,b])
    let delete = batch(.delete, from: group.id, to: nil)!
    precondition(delete.groups[0].entries == [c] && delete.groups[1] == other && delete.affected == 2)
    precondition(book == original)

    var history = PersonalHistory()
    book.replacePersonal(delete.groups)
    history.record(before: original, after: book)
    let priorSwitch = book
    book.setBuiltIn(false)
    history.record(before: priorSwitch, after: book)
    book.replacePersonal(history.last!)
    history.consume()
    precondition(book.personal == original.personal && book.builtIn?.enabled == false && history.last == nil)
    book.replacePersonal([preset])
    precondition(book.personal == original.personal)
    for i in 0..<12 {
        let before = book
        book.editPersonal(group.id) { $0.name = "Edit \(i)" }
        history.record(before: before, after: book)
    }
    for _ in 0..<10 { book.replacePersonal(history.last!); history.consume() }
    precondition(history.last == nil && book.personal.first?.name == "Edit 1")
    print("Passed multiple selection, move, copy, batch deletion, duplicate handling and 10-step undo")

    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: file) }
    let encoded = try PersonalBackup.export(original)
    try encoded.write(to: file)
    let text = String(decoding: encoded, as: UTF8.self)
    precondition(!text.contains(preset.name) && !text.contains("builtIn"))
    for entry in preset.entries { precondition(!text.contains(entry.host)) }
    let imported = try PersonalBackup.read(file)
    let restored = imported.restore(into: book, replacing: true)
    precondition(restored.groups.count == 2 && restored.affected == 4)
    precondition(restored.groups[0].id != group.id && restored.groups[0].symbol == group.symbol)
    precondition(restored.groups[0].entries[0].id != a.id && !restored.groups[0].enabled)
    precondition(restored.groups[0].selected == [a.host, c.host] && restored.groups[1].selected.isEmpty)
    book.replacePersonal(restored.groups)
    precondition(book.builtIn?.enabled == false && book.active.isEmpty)
    let identical = imported.restore(into: book, replacing: false)
    precondition(identical.groups == book.personal && identical.affected == 0 && identical.skipped == 4)
    let local = BlockGroup(name: "VIDEO", entries: [DomainRule(host: a.host, enabled: false)])
    book.replacePersonal([local])
    let merged = imported.restore(into: book, replacing: false)
    precondition(merged.addedGroups == 1 && merged.affected == 3 && merged.skipped == 1)
    precondition(merged.groups[0].enabled && merged.groups[0].selected == [c.host])
    precondition(merged.groups[0].id == local.id && merged.groups[0].entries.first == local.entries.first)
    book.replacePersonal(merged.groups)
    precondition(book.active == [c.host] && book.builtIn?.entries == preset.entries)

    func reject(_ data: Data) { precondition((try? PersonalBackup(data)) == nil) }
    reject(Data("{}".utf8))
    reject(Data(repeating: 32, count: PersonalBackup.limit + 1))
    reject(Data(encoded.dropLast()))
    var raw = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
    raw["version"] = 2
    reject(try JSONSerialization.data(withJSONObject: raw))
    raw["version"] = 1
    for bad in [[preset], [group,group], [BlockGroup(name: " ")], [BlockGroup(name: "Test", entries: [a,a])],
                [BlockGroup(name: BlockGroup.builtInName)], [BlockGroup(name: "Test", entries: [DomainRule(host: "https://invalid.example")])]] {
        raw["groups"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(bad))
        reject(try JSONSerialization.data(withJSONObject: raw))
    }
    precondition((try? PersonalBackup.export(initial)) == nil)
    print("Passed personal backup file round trip, merge, replace, preset exclusion and invalid file rejection")
}
