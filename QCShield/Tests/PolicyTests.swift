import Foundation

@main
enum PolicyTests {
    // A full IPv4 + UDP + DNS question for the virtual resolver.
    static func datagram(_ name: String, _ type: UInt8) -> [UInt8] {
        var p: [UInt8] = [0x45,0,0,0,0,1,0,0,64,17,0,0,192,0,2,2,192,0,2,53,
                          0xab,0xcd,0,53,0,0,0,0,0x12,0x34,1,0,0,1,0,0,0,0,0,0]
        for part in name.split(separator: ".") {
            p.append(UInt8(part.utf8.count))
            p.append(contentsOf: part.utf8)
        }
        p += [0,0,type,0,1]
        p[2] = UInt8(p.count >> 8)
        p[3] = UInt8(p.count & 255)
        p[24] = UInt8((p.count - 20) >> 8)
        p[25] = UInt8((p.count - 20) & 255)
        return p
    }

    static func main() throws {
        let file = URL(fileURLWithPath: "Shared/domains.txt")
        let names = try String(contentsOf: file, encoding: .utf8)
            .split(whereSeparator: { $0.isNewline }).map(String.init)
        var book = RuleBook.defaults(file: file)
        precondition(book.groups.count == 1 && book.active == names.sorted() && names.count == 11)
        let config = Policy.configuration(for: book.active)
        let data = try PropertyListSerialization.data(fromPropertyList: config, format: .binary, options: 0)
        let saved = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        guard let policy = Policy(saved, rules: nil) else { fatalError("Missing policy") }
        precondition(policy.zones == names.sorted())
        precondition(Set(policy.routes) == Set(["push.apple.com", "icloud.com", "gs.apple.com",
                                               "identity.apple.com", "appleid.apple.com", "ax.init.itunes.apple.com"]))
        precondition(Policy(nil, rules: file) == nil)
        precondition(Policy(["group": "block-my-iphone.v1"], rules: file) == nil)
        let legacy: [String: Any] = ["group": "block-my-iphone.v2", "includeSubdomains": true]
        precondition(Policy(legacy, rules: file)?.zones == policy.zones && !Policy.isCurrent(legacy))
        precondition(Policy(legacy, rules: nil) == nil)
        precondition(Policy(Policy.configuration(for: [])) == nil)
        precondition(Policy(Policy.configuration(for: ["", "example.org"])) == nil)
        var disabled = config
        disabled["includeSubdomains"] = false
        precondition(Policy(disabled, rules: file) == nil)

        let batch = DomainBatch("  EXAMPLE.org. , https://Example.org/login?x=1 ; *.News.example.net\nnews.example.net\nhttps://Video.example.com:8080/page")
        precondition(batch.hosts == ["example.org", "news.example.net", "video.example.com"])
        precondition(batch.invalid.isEmpty && batch.repeated == 2)
        let duplicates = DomainBatch("example.org, other.example", excluding: Set(batch.hosts))
        precondition(duplicates.hosts == ["other.example"] && duplicates.repeated == 1)
        for invalid in ["localhost", "ftp://example.com", "https://name:password@host.example", "127.0.0.1",
                        "https://[::1]", "*", ".", "a..b", "foo-.com", "-bar.net", "abc def.com",
                        String(repeating: "a", count: 64) + ".example", "https://", "ex_ample.net"] {
            precondition(Hostname.normalize(invalid) == nil, "Invalid value accepted: " + invalid)
        }
        precondition(DomainBatch("test.org,127.0.0.1,example.io").invalid == [2])
        let personal = BlockGroup(name: "Video", entries: batch.hosts.map { DomainRule(host: $0) })
        book.groups.append(personal)
        precondition(book.hasName("video") && !book.hasName("Video", except: personal.id))
        book.groups[0].enabled = false
        precondition(book.active == batch.hosts.sorted() && book.activeGroupCount == 1)
        let custom = DNSFilter(policy: Policy(Policy.configuration(for: book.active))!)
        precondition(custom.answer(datagram("CDN.Example.ORG", 1))?.blocked == true)
        precondition(custom.answer(datagram("appleid.apple.com", 1))?.blocked == false)
        precondition(custom.answer(datagram("notexample.org", 28))?.blocked == false)
        book.groups[1].entries[0].enabled = false
        precondition(book.coveringRule(for: "www.example.org") == nil)
        book.groups[1].entries[0].host = "new.example.org"
        book.groups[1].entries[0].enabled = true
        book.groups[1].name = "Bản tin"
        book.groups[1].entries.append(DomainRule(host: "example.org"))
        precondition(book.coveringRule(for: "new.example.org", excluding: book.groups[1].entries[0].id) == "example.org")
        let compact = Policy(Policy.configuration(for: book.active))!
        precondition(!compact.routes.contains("new.example.org") && compact.blocks("new.example.org"))
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let storage = dir.appendingPathComponent("groups.json")
        try book.store(at: storage)
        let restored = try RuleBook.read(at: storage)
        precondition(restored == book)
        book.groups.remove(at: 1)
        try book.store(at: storage)
        let empty = try RuleBook.read(at: storage)
        precondition(empty.active.isEmpty && empty.groups.count == 1)
        print("Passed group CRUD, local persistence, URL cleanup, deduplication, dynamic routing and migration")
        let filter = DNSFilter(policy: policy)
        let matches = names + names.map { "srv." + $0 } + names.map { "a.B." + $0.uppercased() }
        let controls = ["apple.com", "itunes.apple.com", "other.apple.com", "example.org",
                        "xpush.apple.com", "noticloud.com", "icloud.com.example.org",
                        "push.apple.com.invalid", "appleid.apple.com.example"]
        var count = 0
        for (cases, shouldBlock) in [(matches, true), (controls, false)] {
            for host in cases {
                for kind: UInt8 in [1, 28, 64, 65] {
                    guard let r = filter.answer(datagram(host, kind)) else { fatalError("Missing answer") }
                    precondition(r.blocked == shouldBlock && r.host == host.lowercased())
                    precondition(r.packet[28] == 0x12 && r.packet[29] == 0x34)
                    precondition(r.packet[31] == (shouldBlock ? 0x83 : 0x85))
                    precondition(r.packet.count <= 512)
                    count += 1
                }
            }
        }
        precondition(filter.answer([]) == nil)
        var stats = DNSStats()
        stats.record(host: names[0], blocked: true, written: false)
        stats.record(host: controls[0], blocked: false, written: true)
        precondition(stats.blocked == 0 && stats.writeErrors == 1)
        stats.record(host: names[0], blocked: true, written: true)
        stats.beginTest(in: policy)
        let probe = stats.testName!
        let response = filter.answer(datagram(probe, 28))!
        stats.record(host: response.host, blocked: response.blocked, written: true)
        let decoded = try JSONDecoder().decode(DNSStats.self, from: JSONEncoder().encode(stats))
        precondition(decoded.testAnswered && decoded.blocked == 1 && decoded.testName == probe)
        stats.beginTest(in: policy)
        precondition(!stats.testAnswered && stats.testName != probe)
        print("Passed \(count) integrated policy/packet cases, profile migration and DNS counters")
    }
}
