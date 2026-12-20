import Foundation
import NetworkExtension
import Darwin

// All mutable session state lives on one queue. Each tunnel run and each
// authorization attempt have separate identities, including across wake events.
final class PacketTunnelProvider: NEPacketTunnelProvider, @unchecked Sendable {
    private let queue = DispatchQueue(label: "QCShield.DNS")
    private var generation = 0
    private var running = false
    private var filter: DNSFilter?
    private var stats = DNSStats()
    private var full: Policy?
    private var fallback: Policy?
    private var secret: String?
    private var lease: TunnelLease?
    private var check: Task<Void, Never>?
    private var cutoff: Task<Void, Never>?
    private var attempt = 0
    private var checking = false
    private var applying = false
    private var routes: [String] = []
    private var retrySettings: DispatchWorkItem?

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
        let token = restricted ? options?["qcGrant"] as? String : nil
        guard !restricted || token != nil else { completionHandler(denial()); return }
        queue.async {
            self.reset()
            let id = self.generation
            self.check = Task {
                do {
                    let start = ContinuousClock().now
                    var initial: TunnelLease?
                    if let token = token {
                        let grant = try await Activation.verify(token)
                        initial = TunnelLease(grant, started: start)
                    }
                    try Task.checkCancellation()
                    try await self.setTunnelNetworkSettings(self.settings(policy))
                    let validated = initial
                    self.queue.async {
                        guard self.generation == id else { completionHandler(self.denial()); return }
                        self.full = policy
                        self.fallback = policy.withoutPreset(personal)
                        self.secret = token
                        self.filter = DNSFilter(policy: policy)
                        self.routes = policy.routes
                        self.running = true
                        self.check = nil
                        if let lease = validated {
                            self.accept(lease, in: id)
                        }
                        self.read(id)
                        completionHandler(nil)
                    }
                } catch { completionHandler(error) }
            }
        }
    }

    private func settings(_ policy: Policy?) -> NEPacketTunnelNetworkSettings {
        let address = "192.0.2.53"
        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "192.0.2.1")
        let ip = NEIPv4Settings(addresses: ["192.0.2.2"], subnetMasks: ["255.255.255.255"])
        ip.includedRoutes = [NEIPv4Route(destinationAddress: address, subnetMask: "255.255.255.255")]
        settings.ipv4Settings = ip
        settings.mtu = 4096
        // No rules means no DNS override. An empty matchDomains array would
        // accidentally route all DNS through the tunnel.
        if let policy = policy {
            let dns = NEDNSSettings(servers: [address])
            dns.matchDomains = policy.routes
            dns.matchDomainsNoSearch = true
            settings.dnsSettings = dns
        }
        return settings
    }

    // Only one settings change may run at once. A successful verification
    // during a transition queues restoration of the current desired routes.
    private func reconcileRoutes(_ id: Int) {
        guard generation == id, running, !applying else { return }
        retrySettings?.cancel()
        retrySettings = nil
        let desired = filter?.policy
        let target = desired?.routes ?? []
        guard routes != target else { return }
        applying = true
        setTunnelNetworkSettings(settings(desired)) { [weak self] error in
            guard let self = self else { return }
            self.queue.async {
                guard self.generation == id, self.running else { return }
                self.applying = false
                if error == nil {
                    self.routes = target
                    self.reconcileRoutes(id)
                } else {
                    let retry = DispatchWorkItem { [weak self] in self?.reconcileRoutes(id) }
                    self.retrySettings = retry
                    self.queue.asyncAfter(deadline: .now() + 3, execute: retry)
                }
            }
        }
    }

    private func accept(_ next: TunnelLease, in id: Int) {
        lease = next
        cutoff?.cancel()
        let clock = ContinuousClock()
        if next.phase(at: clock.now) == .active {
            filter = full.map { DNSFilter(policy: $0) }
            stats.waitingForKey = false
            stats.presetEnded = false
            reconcileRoutes(id)
        }
        cutoff = Task { [weak self] in
            for point in [next.renewBy, next.expires] {
                do { try await clock.sleep(until: point) } catch { return }
                guard !Task.isCancelled else { return }
                self?.queue.async { [weak self] in self?.enforce(id) }
            }
        }
        enforce(id)
        guard lease != nil else { return }
        let nextCheck = min(clock.now.advanced(by: .seconds(60)),
                            max(clock.now.advanced(by: .seconds(5)), next.renewBy.advanced(by: .seconds(-10))))
        schedule(id, at: nextCheck)
    }

    private func schedule(_ id: Int, at date: ContinuousClock.Instant) {
        check?.cancel()
        attempt += 1
        let ticket = attempt
        check = Task { [weak self] in
            do { try await ContinuousClock().sleep(until: date) } catch { return }
            self?.queue.async { [weak self] in
                guard let self = self, self.generation == id, self.attempt == ticket else { return }
                self.verifyNow(id)
            }
        }
    }

    private func verifyNow(_ id: Int) {
        guard generation == id, running, !checking, let token = secret else { return }
        check?.cancel()
        attempt += 1
        let ticket = attempt
        checking = true
        check = Task { [weak self] in
            let start = ContinuousClock().now
            let result: Result<TunnelLease, ActivationError>
            do {
                result = .success(TunnelLease(try await Activation.verify(token), started: start))
            } catch {
                result = .failure(error as? ActivationError ?? .offline)
            }
            guard !Task.isCancelled else { return }
            self?.queue.async { [weak self] in
                guard let self = self, self.generation == id, self.attempt == ticket else { return }
                self.checking = false
                self.check = nil
                switch result {
                case .success(let fresh): self.accept(fresh, in: id)
                case .failure(let reason):
                    guard let delay = TunnelLease.retryDelay(reason) else {
                        self.suspendPreset(id, ended: true)
                        return
                    }
                    self.enforce(id)
                    if self.lease != nil {
                        self.schedule(id, at: ContinuousClock().now.advanced(by: .seconds(delay)))
                    }
                }
            }
        }
    }

    private func enforce(_ id: Int) {
        guard generation == id, let lease = lease else { return }
        switch lease.phase(at: ContinuousClock().now) {
        case .active: break
        case .awaitingVerification:
            if !stats.waitingForKey { suspendPreset(id, ended: false) }
        case .ended: suspendPreset(id, ended: true)
        }
    }

    private func suspendPreset(_ id: Int, ended: Bool) {
        if ended {
            attempt += 1
            check?.cancel()
            cutoff?.cancel()
            check = nil
            cutoff = nil
            checking = false
            lease = nil
            secret = nil
        }
        stats.presetEnded = ended
        stats.waitingForKey = !ended
        stats.testName = nil
        stats.testAnswered = false
        filter = fallback.map { DNSFilter(policy: $0) }
        reconcileRoutes(id)
    }

    override func wake() {
        queue.async {
            guard self.running else { return }
            let id = self.generation
            self.enforce(id)
            self.verifyNow(id)
        }
    }

    private func reset() {
        generation += 1
        attempt += 1
        running = false
        check?.cancel()
        cutoff?.cancel()
        retrySettings?.cancel()
        retrySettings = nil
        check = nil
        cutoff = nil
        filter = nil
        full = nil
        fallback = nil
        secret = nil
        lease = nil
        checking = false
        applying = false
        routes = []
        stats = DNSStats()
    }

    override func stopTunnel(with reason: NEProviderStopReason,
                             completionHandler: @escaping () -> Void) {
        queue.async {
            self.reset()
            completionHandler()
        }
    }

    override func handleAppMessage(_ messageData: Data,
                                   completionHandler: ((Data?) -> Void)? = nil) {
        queue.async {
            guard self.running else { completionHandler?(nil); return }
            self.enforce(self.generation)
            completionHandler?(self.stats.reply(to: messageData, policy: self.filter?.policy))
        }
    }

    private func read(_ token: Int) {
        packetFlow.readPackets { [weak self] packets, families in
            guard let self = self else { return }
            self.queue.async {
                guard self.generation == token, self.running else { return }
                self.enforce(token)
                if let filter = self.filter {
                    for (packet, family) in zip(packets, families) where family.int32Value == AF_INET {
                        guard let result = filter.answer([UInt8](packet)) else { continue }
                        let written = self.packetFlow.writePackets([result.packet], withProtocols: [family])
                        self.stats.record(host: result.host, blocked: result.blocked, written: written,
                                          category: filter.policy.category(for: result.host))
                    }
                }
                // Remain ready to read when a temporary verification pause ends.
                self.read(token)
            }
        }
    }
}
