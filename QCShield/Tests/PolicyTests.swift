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
        let locked = FilterSelection(book.permitted(false))
        precondition(locked.domains.isEmpty && !locked.protected && book.active.count == 11)
        var mixed = book
        mixed.addPersonal(BlockGroup(name: "Cá nhân", entries: [DomainRule(host: "private.example")]))
        let open = FilterSelection(mixed.permitted(true)), free = FilterSelection(mixed.permitted(false))
        precondition(open.protected && open.domains.count == 12 && free.domains == ["private.example"])
        precondition(open.personal == free.domains && !free.protected)
        precondition(open.configuration["qcGrant"] == nil && open.configuration["requiresActivation"] as? Bool == true)
        precondition(!Policy.isCurrent(["schema":"qcshield-groups-v1","includeSubdomains":true]))
        precondition(Activation.clean(" QC-01234567-89abcdef-01234567-89ABCDEF ") == "0123456789ABCDEF0123456789ABCDEF")
        precondition(Activation.clean("QC-INVALID") == nil)
        for (span,lease) in [(-1,0),(0,0),(45,45),(7200,180)] {
            precondition(Grant(server: 1000, deadline: 1000 + span, suffix: "123456", token: nil).validFor == lease)
        }
        print("Passed locked preset, mixed VPN scope, legacy profile rejection, key syntax and lease limits")
        precondition(KeyClock.format(-10) == "Đã hết hạn" && KeyClock.format(0) == "Đã hết hạn")
        precondition(KeyClock.format(29) == "00:00:29" && KeyClock.format(3600) == "01:00:00")
        precondition(KeyClock.format(90061) == "1 ngày 01:01:01")
        precondition(HardwareName.model("iPhone17,2") == "iPhone 16 Pro Max")
        precondition(HardwareName.model("iPhone99,1") == "iPhone99,1")
        let example = Data(#"{"server":1000,"deadline":1020,"suffix":"123456","deviceLimit":4,"uid":"test"}"#.utf8)
        let decodedKey = try JSONDecoder().decode(Grant.self, from: example)
        precondition(decodedKey.deviceLimit == 4 && decodedKey.validFor == 20 && decodedKey.uid == "test")
        let ownReply = Data(#"{"server":11800,"deadline":47800,"suffix":"123456","deviceLimit":10000,"registered":11800}"#.utf8)
        let laterReply = Data(#"{"server":22600,"deadline":47800,"suffix":"123456","deviceLimit":10000,"registered":11800}"#.utf8)
        let own = try JSONDecoder().decode(Grant.self, from: ownReply)
        let later = try JSONDecoder().decode(Grant.self, from: laterReply)
        precondition(own.deviceLimit == 10000 && own.registeredAt?.timeIntervalSince1970 == 11800)
        precondition(later.registeredAt == own.registeredAt && decodedKey.registeredAt == nil)
        precondition(KeyClock.format(own.deadline - own.server) == "10:00:00")
        precondition(KeyClock.format(later.deadline - later.server) == "07:00:00")
        print("Passed model labels, 10000-seat response, device start, reinstall countdown and legacy decoding")
        try testPrivacyFilters(book)
        try testPersonalTools(book)
        let preset = book.builtIn!
        precondition(preset.name == "Block My iPhone" && preset.visibleEntries.isEmpty)
        precondition(book.personal.isEmpty && book.addTarget == nil && preset.matches("my iphone"))
        for name in names {
            precondition(!preset.matches(name))
            precondition(book.coverageLabel(for: name) == preset.name)
        }
        precondition(!book.editPersonal(preset.id) { $0.entries.removeAll() })
        book.removePersonal(preset.id)
        precondition(book.builtIn == preset)
        book.setBuiltIn(false)
        precondition(book.active.isEmpty)
        book.setBuiltIn(true)
        precondition(book.active == names.sorted())

        // Round-trip an actual 1.4 representation with no origin property.
        let old = BlockGroup(name: "Dịch vụ Apple", symbol: "globe",
                             entries: names.map { DomainRule(host: $0) }, origin: nil)
        let oldCustom = BlockGroup(name: "Công việc", entries: [DomainRule(host: "one.example")], origin: nil)
        let oldData = try JSONEncoder().encode(RuleBook(groups: [oldCustom, old]))
        precondition(!String(decoding: oldData, as: UTF8.self).contains("origin"))
        var migrated = try JSONDecoder().decode(RuleBook.self, from: oldData)
        migrated.migrate(file: file)
        precondition(migrated.builtIn?.id == old.id && migrated.builtIn?.visibleEntries.isEmpty == true)
        precondition(migrated.personal.count == 1 && migrated.addTarget?.id == oldCustom.id)
        precondition(migrated.personal.first?.matches("one.example") == true)
        precondition(migrated.active == (names + ["one.example"]).sorted())
        let migratedOnce = migrated
        migrated.migrate(file: file)
        precondition(migrated == migratedOnce)
        precondition(migrated.editPersonal(oldCustom.id) { $0.entries.append(DomainRule(host: "two.example")) })
        precondition(migrated.active.contains("two.example"))
        precondition(migrated.editPersonal(oldCustom.id) { $0.entries[1].host = "three.example" })
        precondition(!migrated.active.contains("two.example") && migrated.active.contains("three.example"))
        precondition(migrated.editPersonal(oldCustom.id) { $0.entries.remove(at: 1) })
        precondition(!migrated.active.contains("three.example"))
        migrated.removePersonal(oldCustom.id)
        precondition(migrated.personal.isEmpty && migrated.active == names.sorted())
        let sameName = BlockGroup(name: "Dịch vụ Apple", entries: [DomainRule(host: "test.example")])
        migrated.addPersonal(sameName)
        precondition(migrated.addTarget == sameName && !sameName.visibleEntries.isEmpty)
        var partial = old
        partial.entries.removeFirst()
        partial.entries[0].enabled = false
        partial.entries.append(DomainRule(host: "added.example"))
        var edited = RuleBook(groups: [partial])
        let before = edited.active
        edited.migrate(file: file)
        precondition(edited.active == before && edited.personal.first?.selected == ["added.example"])
        precondition(edited.builtIn?.entries.count == 11 && edited.builtIn?.selected.count == 9)
        edited.setBuiltIn(false)
        precondition(edited.active == ["added.example"])
        edited.setBuiltIn(true)
        precondition(edited.active == (names + ["added.example"]).sorted())
        var deleted = RuleBook(groups: [oldCustom])
        deleted.migrate(file: file)
        precondition(deleted.active == ["one.example"] && deleted.builtIn?.enabled == false)
        print("Passed 1.4 migration, hidden group, active scope, personal rule CRUD and deduplication checks")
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
        precondition(book.coverageLabel(for: "www.example.org") == nil)
        book.groups[1].entries[0].host = "new.example.org"
        book.groups[1].entries[0].enabled = true
        book.groups[1].name = "Bản tin"
        book.groups[1].entries.append(DomainRule(host: "example.org"))
        precondition(book.coverageLabel(for: "new.example.org", excluding: book.groups[1].entries[0].id) == "example.org")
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

        // The exact same producer and receiver code is used by extension and app.
        var tunnel = DNSStats()
        var meter = CounterReadings()
        let firstRead = meter.begin()
        precondition(meter.accept(tunnel.reply(to: DNSStats.snapshot, policy: policy), ticket: firstRead))
        precondition(meter.value?.blocked == 0 && meter.failures == 0)
        let actual = filter.answer(datagram(names[0], 1))!
        tunnel.record(host: actual.host, blocked: actual.blocked, written: true)
        let realRead = meter.begin()
        precondition(meter.accept(tunnel.reply(to: DNSStats.snapshot, policy: policy), ticket: realRead))
        precondition(meter.value?.blocked == 1)
        let updated = meter.updated
        for bad in [nil, Data(), Data("{}".utf8), Data(#"{"blocked":-1}"#.utf8)] as [Data?] {
            let request = meter.begin()
            precondition(!meter.accept(bad, ticket: request))
            precondition(meter.value?.blocked == 1 && meter.updated == updated && meter.pending == nil)
        }
        let stale = meter.begin()
        let newest = meter.begin()
        precondition(!meter.accept(Data(#"{"blocked":0}"#.utf8), ticket: stale))
        precondition(meter.pending == newest)
        precondition(meter.accept(Data(#"{"blocked":2}"#.utf8), ticket: newest))
        precondition(meter.failures == 0 && meter.value?.blocked == 2 && meter.value?.writeErrors == 0)
        let invalidatedTicket = meter.begin()
        meter = CounterReadings()
        precondition(!meter.accept(Data(#"{"blocked":99}"#.utf8), ticket: invalidatedTicket) && meter.value == nil)
        tunnel.waitingForKey = true
        let paused = meter.begin()
        precondition(meter.accept(tunnel.reply(to: DNSStats.snapshot, policy: nil), ticket: paused))
        precondition(meter.value?.waitingForKey == true && meter.value?.blocked == 1)
        precondition(tunnel.reply(to: DNSStats.beginTest, policy: nil) == nil)
        precondition(tunnel.reply(to: Data(), policy: policy) == nil)
        tunnel.waitingForKey = false
        let test = meter.begin()
        precondition(meter.accept(tunnel.reply(to: DNSStats.beginTest, policy: policy), ticket: test))
        let name = meter.value!.testName!
        tunnel.record(host: name, blocked: true, written: true)
        let success = meter.begin()
        precondition(meter.accept(tunnel.reply(to: DNSStats.snapshot, policy: policy), ticket: success))
        precondition(meter.value?.testAnswered == true && meter.value?.blocked == 1)
        print("Passed provider snapshot, nil, timeout, invalid payload, delayed reply, legacy decoding, reset, pending and probe")

        let start = ContinuousClock().now
        let original = Grant(server: 5000, deadline: 8600, suffix: "123456", token: nil)
        let firstLease = TunnelLease(original, started: start)
        let wakeTime = start.advanced(by: .seconds(700))
        precondition(firstLease.phase(at: start.advanced(by: .seconds(179))) == .active)
        precondition(firstLease.phase(at: start.advanced(by: .seconds(180))) == .awaitingVerification)
        precondition(firstLease.phase(at: wakeTime) == .awaitingVerification)
        let awake = Grant(server: 5700, deadline: 8600, suffix: "123456", token: nil)
        let renewed = TunnelLease(awake, started: wakeTime)
        precondition(renewed.phase(at: wakeTime) == .active && renewed.expires == firstLease.expires)
        precondition(renewed.phase(at: firstLease.expires) == .ended)
        let short = TunnelLease(Grant(server: 5000, deadline: 5020, suffix: "123456", token: nil), started: start)
        precondition(short.phase(at: start.advanced(by: .seconds(20))) == .ended)
        precondition(TunnelLease.retryDelay(.offline) == 12 && TunnelLease.retryDelay(.limited) == 60)
        for error in [ActivationError.expired, .invalid, .blocked, .revoked] {
            precondition(TunnelLease.retryDelay(error) == nil)
        }
        print("Passed lock, wake, network retry, revocation and hard expiry boundaries")
    }
}
