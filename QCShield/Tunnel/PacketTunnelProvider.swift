import Foundation
import NetworkExtension
import Darwin

// The provider bridges NE callbacks and tasks. All mutable session state is accessed
// only on the serial DNS queue. The async checks capture immutable scopes and IDs.
final class PacketTunnelProvider: NEPacketTunnelProvider, @unchecked Sendable {
    private let queue = DispatchQueue(label: "QCShield.DNS")
    private var generation = 0
    private var filter: DNSFilter?
    private var stats = DNSStats()
    private var fallback: Policy?
    private var until: ContinuousClock.Instant?
    private var check: Task<Void, Never>?
    private var cutoff: Task<Void, Never>?

    private func denial() -> NSError {
        NSError(domain: "QCShield", code: 1, userInfo: [
            NSLocalizedDescriptionKey: "Mở QCShield để kiểm tra key và áp dụng lại danh sách."
        ])
    }

    override func startTunnel(options: [String: NSObject]?,
                              completionHandler: @escaping (Error?) -> Void) {
        guard let proto = protocolConfiguration as? NETunnelProviderProtocol,
              let config = proto.providerConfiguration, Policy.isCurrent(config),
              let policy = Policy(config), let restricted = config["requiresActivation"] as? Bool,
              let personal = config["personal"] as? [String], Set(personal).isSubset(of: policy.zones),
              restricted || personal.sorted() == policy.zones else {
            completionHandler(denial())
            return
        }
        let secret = options?["qcGrant"] as? String
        guard !restricted || secret != nil else { completionHandler(denial()); return }
        queue.async {
            self.generation += 1
            let id = self.generation
            self.fallback = Policy(Policy.configuration(for: personal))
            self.check = Task {
                do {
                    let start = ContinuousClock().now
                    var limit: ContinuousClock.Instant?
                    if restricted, let secret = secret {
                        let grant = try await Activation.verify(secret)
                        limit = start.advanced(by: .seconds(grant.validFor))
                    }
                    guard !Task.isCancelled else { completionHandler(self.denial()); return }
                    try await self.setTunnelNetworkSettings(self.settings(policy))
                    let expiry = limit
                    self.queue.async {
                        guard self.generation == id else { completionHandler(self.denial()); return }
                        self.stats = DNSStats()
                        self.filter = DNSFilter(policy: policy)
                        if let expiry = expiry, let secret = secret {
                            self.schedule(id, secret, expiry, delay: 60)
                        }
                        self.read(id)
                        completionHandler(nil)
                    }
                } catch { completionHandler(error) }
            }
        }
    }

    private func settings(_ policy: Policy) -> NEPacketTunnelNetworkSettings {
        let address = "192.0.2.53"
        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "192.0.2.1")
        let ip = NEIPv4Settings(addresses: ["192.0.2.2"], subnetMasks: ["255.255.255.255"])
        ip.includedRoutes = [NEIPv4Route(destinationAddress: address, subnetMask: "255.255.255.255")]
        settings.ipv4Settings = ip
        settings.mtu = 4096
        let dns = NEDNSSettings(servers: [address])
        dns.matchDomains = policy.routes
        dns.matchDomainsNoSearch = true
        settings.dnsSettings = dns
        return settings
    }

    // Monotonic deadlines include sleep. A network outage cannot renew a lease.
    private func schedule(_ id: Int, _ token: String, _ end: ContinuousClock.Instant, delay: Int) {
        until = end
        cutoff?.cancel()
        let clock = ContinuousClock()
        cutoff = Task { [weak self] in
            do { try await clock.sleep(until: end) } catch { return }
            self?.queue.async { [weak self] in
                guard let self = self, self.until == end else { return }
                self.expire(id)
            }
        }
        let retry = min(clock.now.advanced(by: .seconds(delay)),
                        max(clock.now.advanced(by: .seconds(5)), end.advanced(by: .seconds(-10))))
        check = Task { [weak self] in
            do { try await clock.sleep(until: retry) } catch { return }
            let start = clock.now
            do {
                let grant = try await Activation.verify(token)
                let limit = start.advanced(by: .seconds(grant.validFor))
                self?.queue.async { [weak self] in
                    guard let self = self, self.generation == id, self.until == end else { return }
                    self.schedule(id, token, limit, delay: 60)
                }
            } catch {
                let reason = error as? ActivationError ?? .offline
                self?.queue.async { [weak self] in
                    guard let self = self, self.generation == id, self.until == end else { return }
                    switch reason {
                    case .offline, .limited: self.schedule(id, token, end, delay: 25)
                    default: self.expire(id)
                    }
                }
            }
        }
    }

    private func expire(_ id: Int) {
        guard generation == id, until != nil else { return }
        until = nil
        check?.cancel()
        cutoff?.cancel()
        stats.presetEnded = true
        stats.testName = nil
        filter = nil
        guard let remaining = fallback else { cancelTunnelWithError(denial()); return }
        filter = DNSFilter(policy: remaining)
        setTunnelNetworkSettings(settings(remaining)) { error in
            self.queue.async {
                if self.generation == id, let error = error { self.cancelTunnelWithError(error) }
            }
        }
    }

    override func stopTunnel(with reason: NEProviderStopReason,
                             completionHandler: @escaping () -> Void) {
        queue.async {
            self.generation += 1
            self.check?.cancel()
            self.cutoff?.cancel()
            self.check = nil
            self.cutoff = nil
            self.filter = nil
            self.until = nil
            self.fallback = nil
            self.stats = DNSStats()
            completionHandler()
        }
    }

    override func handleAppMessage(_ messageData: Data,
                                   completionHandler: ((Data?) -> Void)? = nil) {
        queue.async {
            guard let filter = self.filter else { completionHandler?(nil); return }
            if messageData == DNSStats.beginTest {
                self.stats.beginTest(in: filter.policy)
            } else if messageData != DNSStats.snapshot {
                completionHandler?(nil)
                return
            }
            completionHandler?(try? JSONEncoder().encode(self.stats))
        }
    }

    private func read(_ token: Int) {
        packetFlow.readPackets { [weak self] packets, families in
            guard let self = self else { return }
            self.queue.async {
                guard self.generation == token else { return }
                if let end = self.until, ContinuousClock().now >= end { self.expire(token) }
                guard let filter = self.filter else { return }
                for (packet, family) in zip(packets, families) where family.int32Value == AF_INET {
                    guard let result = filter.answer([UInt8](packet)) else { continue }
                    let written = self.packetFlow.writePackets([result.packet], withProtocols: [family])
                    self.stats.record(host: result.host, blocked: result.blocked, written: written)
                }
                self.read(token)
            }
        }
    }
}
