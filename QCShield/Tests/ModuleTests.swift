import Foundation

func testLocalModules() throws {
    func mustReject<T>(_ action: () throws -> T) {
        do {
            _ = try action()
            preconditionFailure("Unexpectedly accepted invalid input")
        } catch {}
    }
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tmp) }
    let input = tmp.appendingPathComponent("example.conf")
    let storage = tmp.appendingPathComponent("store/modules.json")
    var list = try ModuleList.load(from: storage)
    let initial = list.items[0]
    let sample = try ModuleHeader.read(URL(fileURLWithPath: "Examples/Locket.txt"))
    precondition(initial.name == sample.name && initial.detail == sample.detail)
    precondition(!initial.enabled && initial.run(.photos) == nil)

    let source = "\u{feff}#!name= Locket \r\n#!desc=Thử = mẫu\r\n[Script]\r\n" +
        "ignored=https://example.invalid/untrusted.js\r\n[MITM]\r\nignored=secret\r\n#!name=Other"
    try Data(source.utf8).write(to: input)
    let header = try ModuleHeader.read(input)
    precondition(header.name == "Locket" && header.detail == "Thử = mẫu")
    try list.install(header)
    precondition(list.items.count == 1 && list.items[0].id == initial.id)
    list.enable(initial.id, true)
    let active = list.items[0]
    precondition(active.run(.photos) == .album(["sun.max.fill", "mountain.2.fill", "moon.stars.fill"]))
    precondition(active.run(.empty) == .empty && active.run(.unavailable) == .unavailable)
    try list.save(to: storage)
    let raw = try Data(contentsOf: storage)
    let json = try JSONSerialization.jsonObject(with: raw) as! [[String: Any]]
    precondition(Set(json[0].keys) == ["id","name","detail","enabled"])
    let content = String(decoding: raw, as: UTF8.self)
    for ignored in ["example.invalid", "untrusted", "secret", "MITM", "Script", "Other"] {
        precondition(!content.contains(ignored))
    }
    list = try ModuleList.load(from: storage)
    precondition(list.items == [active])
    try list.install(ModuleHeader.parse("#!NAME=locket\n#!description=Thử lại"))
    precondition(list.items.count == 1 && list.items[0].id == initial.id && list.items[0].detail == "Thử lại")
    precondition(list.items[0].run(.photos) == nil)
    list.remove(initial.id)
    try list.save(to: storage)
    list = try ModuleList.load(from: storage)
    precondition(list.items.isEmpty)
    for i in 1...100 { try list.install(ModuleHeader.parse("#!name=Thử \(i)")) }
    mustReject { try list.install(ModuleHeader.parse("#!name=Too many")) }
    try list.install(ModuleHeader.parse("#!name=Thử 6"))
    precondition(list.items.count == 100)
    for invalid in ["", "#!name=  ", "#!name=a\n#!name=b", "[Script]\n#!name=Late",
                    "#!name=a\n#!desc=a\n#!description=b", "#!name=A\u{202e}b", "#!name=N\u{0}ul",
                    "#!name=" + String(repeating: "n", count: 81),
                    "#!name=x\n#!desc=" + String(repeating: "d", count: 501),
                    "#!name=x\n" + String(repeating: "x", count: ModuleHeader.byteLimit)] {
        mustReject { try ModuleHeader.parse(invalid) }
    }
    try Data([0xff, 0xfe]).write(to: input)
    mustReject { try ModuleHeader.read(input) }
    try Data(repeating: 65, count: ModuleHeader.byteLimit + 1).write(to: input)
    mustReject { try ModuleHeader.read(input) }
    mustReject { try ModuleHeader.read(tmp) }
    mustReject { try ModuleHeader.read(URL(string: "https://example.invalid/")!) }
    try Data("invalid".utf8).write(to: storage)
    mustReject { try ModuleList.load(from: storage) }
    print("Passed module import, data isolation, scenarios, switch, replacement, persistence, deletion and limits")
}
