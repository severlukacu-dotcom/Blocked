import Foundation
import NetworkExtension
import Darwin

private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

final class PacketTunnelProvider: NEPacketTunnelProvider {
    // Serialise state, including outstanding DoH callbacks and tunnel shutdown.
    private let queue = DispatchQueue(label: "QCShield.DNS")
    private var session: URLSession?
    private var generation = 0
    private var pending = 0

    override func startTunnel(options: [String: NSObject]?,
                              completionHandler: @escaping (Error?) -> Void) {
        guard let proto = protocolConfiguration as? NETunnelProviderProtocol,
              let policy = Policy(proto.providerConfiguration) else {
            completionHandler(NSError(domain: "QCShield", code: 1, userInfo:
                [NSLocalizedDescriptionKey: "Danh sách lọc không hợp lệ."]))
            return
        }
        let address = "192.0.2.53"
        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "192.0.2.1")
        let ip = NEIPv4Settings(addresses: ["192.0.2.2"], subnetMasks: ["255.255.255.255"])
        ip.includedRoutes = [NEIPv4Route(destinationAddress: address, subnetMask: "255.255.255.255")]
        settings.ipv4Settings = ip
        settings.mtu = 4096
        let dns = NEDNSSettings(servers: [address])
        dns.matchDomains = policy.zones
        dns.matchDomainsNoSearch = true
        settings.dnsSettings = dns
        setTunnelNetworkSettings(settings) { error in
            if let error = error { completionHandler(error); return }
            self.queue.async {
                let config = URLSessionConfiguration.ephemeral
                config.timeoutIntervalForRequest = 4
                config.timeoutIntervalForResource = 6
                config.httpShouldSetCookies = false
                config.urlCache = nil
                self.session = URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
                self.generation += 1
                self.read(policy, self.generation)
                completionHandler(nil)
            }
        }
    }

    override func stopTunnel(with reason: NEProviderStopReason,
                             completionHandler: @escaping () -> Void) {
        queue.async {
            self.generation += 1
            self.session?.invalidateAndCancel()
            self.session = nil
            self.pending = 0
            completionHandler()
        }
    }

    private func read(_ policy: Policy, _ token: Int) {
        packetFlow.readPackets { [weak self] packets, families in
            guard let self = self else { return }
            self.queue.async {
                guard self.generation == token else { return }
                for (packet, family) in zip(packets, families) where family.int32Value == AF_INET {
                    self.handle([UInt8](packet), policy, token)
                }
                self.read(policy, token)
            }
        }
    }

    private func handle(_ packet: [UInt8], _ policy: Policy, _ token: Int) {
        var q = QCQuestion()
        guard qc_parse(packet, packet.count, &q) != 0 else { return }
        let name = String(cString: qc_hostname(&q))
        if policy.zones.contains(where: { qc_matches(name, $0, policy.subdomains ? 1 : 0) != 0 }) {
            reply(packet, rcode: 3) // NXDOMAIN, answered on device
            return
        }
        // iOS routes by suffix. Only a more specific, unblocked child may
        // reach Cloudflare. Never turn this into a general DNS forwarder.
        guard !policy.subdomains,
              policy.zones.contains(where: { qc_belongs(name, $0) != 0 }),
              let session = session, pending < 32 else {
            reply(packet, rcode: 2)
            return
        }
        var query = [UInt8](repeating: 0, count: 512)
        let capacity = query.count
        let size = qc_clean_query(packet, packet.count, &query, capacity)
        guard size > 0 else { return }
        var request = URLRequest(url: URL(string: "https://cloudflare-dns.com/dns-query")!)
        request.httpMethod = "POST"
        request.httpBody = Data(query.prefix(size))
        request.setValue("application/dns-message", forHTTPHeaderField: "Content-Type")
        request.setValue("application/dns-message", forHTTPHeaderField: "Accept")
        pending += 1
        session.dataTask(with: request) { [weak self] data, response, error in
            guard let self = self else { return }
            self.queue.async {
                guard self.generation == token else { return }
                self.pending -= 1
                guard error == nil, let http = response as? HTTPURLResponse, http.statusCode == 200,
                      http.mimeType == "application/dns-message",
                      let data = data, (17...4068).contains(data.count) else {
                    self.reply(packet, rcode: 2)
                    return
                }
                self.reply(packet, rcode: 2, answer: [UInt8](data))
            }
        }.resume()
    }

    private func reply(_ packet: [UInt8], rcode: UInt32, answer: [UInt8]? = nil) {
        var result = [UInt8](repeating: 0, count: 4096)
        let capacity = result.count
        var length = 0
        if let answer = answer {
            length = qc_reply(packet, packet.count, rcode, answer, answer.count, &result, capacity)
        }
        if length == 0 {
            length = qc_reply(packet, packet.count, rcode, nil, 0, &result, capacity)
        }
        guard length > 0 else { return }
        packetFlow.writePackets([Data(result.prefix(length))], withProtocols: [NSNumber(value: AF_INET)])
    }
}
