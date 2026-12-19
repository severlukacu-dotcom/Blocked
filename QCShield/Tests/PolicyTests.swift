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
        precondition(Policy.title == "Block My iPhone")
        let data = try PropertyListSerialization.data(fromPropertyList: Policy.configuration, format: .binary, options: 0)
        let saved = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        guard let policy = Policy(saved, rules: file) else { fatalError("Missing policy") }
        precondition(policy.zones == names && names.count == 11)
        precondition(Set(policy.routes) == Set(["push.apple.com", "icloud.com", "gs.apple.com",
                                               "identity.apple.com", "appleid.apple.com", "ax.init.itunes.apple.com"]))
        precondition(Policy(nil, rules: file) == nil)
        precondition(Policy(["group": "block-my-iphone.v1"], rules: file) == nil)
        precondition(Policy(["domains": names, "includeSubdomains": false], rules: file) == nil)
        precondition(Policy(Policy.configuration, rules: nil) == nil)
        var disabled = Policy.configuration
        disabled["includeSubdomains"] = false
        precondition(Policy(disabled, rules: file) == nil)

        let start = Date(timeIntervalSince1970: 1_800_000_000)
        precondition(SessionLimit.from(options: nil) == .unlimited)
        precondition(SessionLimit.from(options: [SessionLimit.option: NSNumber(value: -1)]) == .unlimited)
        precondition(Policy.configuration[SessionLimit.option] == nil)
        for value in [0, 15, 30, 60] {
            let limit = SessionLimit.from(options: [SessionLimit.option: NSNumber(value: value)])
            precondition(limit.rawValue == value)
            var timed = DNSStats()
            timed.expiresAt = limit.deadline(from: start)
            let restored = try JSONDecoder().decode(DNSStats.self, from: JSONEncoder().encode(timed))
            if value == 0 {
                precondition(restored.expiresAt == nil && !restored.isExpired(at: .distantFuture))
            } else {
                let end = start.addingTimeInterval(Double(value * 60))
                precondition(!restored.isExpired(at: end.addingTimeInterval(-0.1)))
                precondition(restored.isExpired(at: end))
                precondition(restored.isExpired(at: end.addingTimeInterval(3600)))
            }
        }
        print("Session expiry checks passed for unlimited, 15, 30 and 60 minutes")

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
