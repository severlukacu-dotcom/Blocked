import Foundation

/// Used unchanged by the iOS extension and the integration tests on macOS.
struct DNSFilter {
    let policy: Policy

    struct Response {
        let host: String
        let blocked: Bool
        let packet: Data
    }

    func answer(_ packet: [UInt8]) -> Response? {
        var question = QCQuestion()
        guard qc_parse(packet, packet.count, &question) != 0 else { return nil }
        let host = String(cString: qc_hostname(&question))
        let blocked = policy.blocks(host)
        var response = [UInt8](repeating: 0, count: 512)
        let capacity = response.count
        // Refuse unexpected out-of-scope traffic at the private resolver.
        // There is no upstream DNS fallback for a matching name.
        let length = qc_reply(packet, packet.count, blocked ? 3 : 5, &response, capacity)
        guard length > 0 else { return nil }
        return Response(host: host, blocked: blocked, packet: Data(response.prefix(length)))
    }
}
