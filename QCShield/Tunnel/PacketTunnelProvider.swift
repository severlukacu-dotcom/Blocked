import Foundation
import NetworkExtension
import Darwin

final class PacketTunnelProvider: NEPacketTunnelProvider {
    private let queue = DispatchQueue(label: "QCShield.DNS")
    private var generation = 0
    private var filter: DNSFilter?
    private var stats = DNSStats()

    override func startTunnel(options: [String: NSObject]?,
                              completionHandler: @escaping (Error?) -> Void) {
        guard let proto = protocolConfiguration as? NETunnelProviderProtocol,
              let policy = Policy(proto.providerConfiguration) else {
            completionHandler(NSError(domain: "QCShield", code: 1, userInfo:
                [NSLocalizedDescriptionKey: "Hãy tắt VPN và bật lại Block My iPhone trong QCShield để cập nhật cấu hình."]))
            return
        }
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
        setTunnelNetworkSettings(settings) { error in
            if let error = error { completionHandler(error); return }
            self.queue.async {
                self.generation += 1
                self.filter = DNSFilter(policy: policy)
                self.stats = DNSStats()
                self.read(self.generation)
                completionHandler(nil)
            }
        }
    }

    override func stopTunnel(with reason: NEProviderStopReason,
                             completionHandler: @escaping () -> Void) {
        queue.async {
            self.generation += 1
            self.filter = nil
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
                guard self.generation == token, let filter = self.filter else { return }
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
