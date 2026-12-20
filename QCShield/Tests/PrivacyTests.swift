import Foundation

func testPrivacyFilters(_ defaults: RuleBook) throws {
    let old = try JSONEncoder().encode(defaults)
    precondition(!String(decoding: old, as: UTF8.self).contains("savedFilters"))
    var book = try JSONDecoder().decode(RuleBook.self, from: old)
    precondition(book.privacy.enabled.isEmpty && book.permitted(false).active.isEmpty)
    let ads = PrivacyFilter.ads.hosts
    let trackers = PrivacyFilter.tracking.hosts
    let all = ads + trackers
    precondition(ads.count == 80 && trackers.count == 20)
    precondition(Set(all).count == all.count && all.allSatisfy(Hostname.valid))
    precondition(Set(all).isDisjoint(with: defaults.active))
    let controls = ["example.org", "google.com", "youtube.com", "googlevideo.com", "facebook.com",
                    "apple.com", "zalo.me", "vnexpress.net", "notdoubleclick.net",
                    "doubleclick.net.example.org", Activation.endpoint.host!]
    for kind in PrivacyFilter.allCases {
        var single = defaults
        single.privacy.set(kind, enabled: true)
        let selection = FilterSelection(single.permitted(false))
        precondition(selection.domains == kind.hosts && selection.personal == kind.hosts)
        precondition(!selection.protected && single.permitted(false).activeGroupCount == 1)
        book.privacy.set(kind, enabled: true)
    }
    let unlocked = FilterSelection(book)
    let locked = FilterSelection(book.permitted(false))
    precondition(unlocked.protected && unlocked.domains.count == all.count + 11)
    precondition(locked.domains == all.sorted() && unlocked.personal == locked.domains)
    precondition(book.activeGroupCount == 3 && book.personal.isEmpty)
    let encoded = try PropertyListSerialization.data(fromPropertyList: unlocked.configuration, format: .binary, options: 0)
    let config = try PropertyListSerialization.propertyList(from: encoded, format: nil) as! [String: Any]
    let full = Policy(config)!
    let fallback = full.withoutPreset(unlocked.personal)!
    precondition(fallback.routes == all.sorted() && !defaults.active.contains(where: fallback.blocks))
    let filter = DNSFilter(policy: fallback)
    var stats = DNSStats()
    for kind in PrivacyFilter.allCases {
        for zone in kind.hosts {
            for name in [zone, "sub." + zone.uppercased()] {
                for type: UInt8 in [1, 28, 64, 65] {
                    let r = filter.answer(PolicyTests.datagram(name, type))!
                    precondition(r.blocked && r.packet[31] == 0x83)
                    precondition(full.category(for: r.host) == kind && fallback.category(for: r.host) == kind)
                    precondition(book.privacy.match(r.host) == kind)
                    stats.record(host: r.host, blocked: r.blocked, written: true, category: fallback.category(for: r.host))
                }
            }
        }
    }
    for host in controls {
        precondition(!fallback.blocks(host) && fallback.category(for: host) == nil)
        precondition(!filter.answer(PolicyTests.datagram(host, 1))!.blocked)
    }
    stats.beginTest(in: fallback)
    stats.record(host: stats.testName!, blocked: true, written: true, category: .ads)
    stats.record(host: ads[0], blocked: true, written: false, category: .ads)
    stats.record(host: trackers[0], blocked: false, written: true, category: .tracking)
    let reply = stats.reply(to: DNSStats.snapshot, policy: fallback)!
    let counts = try JSONDecoder().decode(DNSStats.self, from: reply)
    precondition(counts.testAnswered && counts.blocked == all.count * 8 && counts.writeErrors == 1)
    precondition(counts.ads == ads.count * 8 && counts.tracking == trackers.count * 8)
    precondition(!String(decoding: reply, as: UTF8.self).contains("privacyZones"))
    let legacy = try JSONDecoder().decode(DNSStats.self, from: Data(#"{"blocked":3}"#.utf8))
    precondition(legacy.ads == 0 && legacy.tracking == 0)
    let bad = Data(#"{"blocked":1,"ads":1,"tracking":1}"#.utf8)
    precondition((try? JSONDecoder().decode(DNSStats.self, from: bad)) == nil)
    print("Passed \(counts.blocked) ad/tracker DNS packet tests, unaffected sites, key fallback and separate counters")

    let skipped = "doubleclick.net"
    book.privacy.set(skipped, in: .ads, blocked: false)
    book.privacy.set(trackers[0], in: .tracking, blocked: false)
    precondition(book.coverageLabel(for: "ad." + skipped) == nil)
    let reduced = Policy(FilterSelection(book).configuration)!
    precondition(!reduced.blocks(skipped) && !reduced.blocks("ad." + skipped) && !reduced.blocks(trackers[0]))
    book.privacy.set(.ads, enabled: false)
    book.privacy.set(.ads, enabled: true)
    let saved = try JSONEncoder().encode(book)
    let restored = try JSONDecoder().decode(RuleBook.self, from: saved)
    precondition(restored == book && !restored.active.contains(skipped))
    book.addPersonal(BlockGroup(name: "Riêng", entries: [DomainRule(host: skipped)]))
    let personal = Policy(FilterSelection(book.permitted(false)).configuration)!
    precondition(personal.blocks(skipped) && personal.category(for: skipped) == nil)
    let backup = try PersonalBackup.export(book)
    precondition(!String(decoding: backup, as: UTF8.self).contains("savedFilters"))
    book.replacePersonal([])
    precondition(!book.active.contains(skipped) && book.privacy == restored.privacy)
    book.privacy.restore(.ads)
    precondition(book.active.contains(skipped) && !book.active.contains(trackers[0]))
    book.privacy.set(.tracking, enabled: false)
    for zone in ads { book.privacy.set(zone, in: .ads, blocked: false) }
    precondition(book.privacy.active.count == 1)
    book.privacy.set(.ads, enabled: false)
    precondition(book.permitted(false).active.isEmpty)
    print("Passed old preferences, exclusions, overlap, personal backup, restore and independent switches")
}
