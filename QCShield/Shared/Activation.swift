import Foundation

/// A transient selection is distinct from saved preferences. A locked preset is
/// excluded from counts, previews and the actual VPN configuration.
extension RuleBook {
    func permitted(_ unlocked: Bool) -> RuleBook {
        guard !unlocked else { return self }
        var copy = self
        copy.setBuiltIn(false)
        return copy
    }
}

struct FilterSelection: Equatable {
    let domains: [String]
    let personal: [String]
    let protected: Bool
    init(_ allowed: RuleBook) {
        domains = allowed.active
        personal = RuleBook(groups: allowed.personal).active
        protected = allowed.builtIn?.enabled == true
    }
    var configuration: [String: Any] {
        var config = Policy.configuration(for: domains)
        config["requiresActivation"] = protected
        config["personal"] = personal
        return config
    }
}

enum ActivationError: Error, LocalizedError {
    case invalid, bound, expired, revoked, offline, storage, limited
    var errorDescription: String? {
        switch self {
        case .invalid: return "Key không hợp lệ hoặc đã được cấp lại."
        case .bound: return "Key đang gắn với máy khác. Hãy nhờ quản trị viên cấp lại."
        case .expired: return "Key đã hết hạn. Bạn có thể yêu cầu gia hạn rồi kiểm tra lại."
        case .revoked: return "Key đã bị thu hồi. Hãy liên hệ quản trị viên."
        case .offline: return "Không thể xác thực. Kiểm tra Internet rồi thử lại."
        case .storage: return "Không truy cập được Keychain. Hãy kiểm tra chữ ký ứng dụng."
        case .limited: return "Quá nhiều yêu cầu. Hãy thử lại sau một phút."
        }
    }
}

struct Grant: Decodable {
    let server: Int
    let deadline: Int
    let suffix: String
    let token: String?
    var validFor: Int { min(180, max(0, deadline - server)) }
    var end: Date { Date(timeIntervalSince1970: Double(deadline)) }
}

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}

enum Activation {
    static let endpoint = URL(string: "https://qcshield-quocchien.chi-n-su-4894.chatgpt.site/v1/")!
    private static let client: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.timeoutIntervalForResource = 10
        return URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    }()
    static func clean(_ text: String) -> String? {
        var s = text.uppercased().filter { !$0.isWhitespace && $0 != "-" }
        if s.hasPrefix("QC") { s.removeFirst(2) }
        guard s.utf8.count == 32, s.utf8.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) })
        else { return nil }
        return s
    }
    static func verify(_ token: String) async throws -> Grant {
        guard token.count == 64 else { throw ActivationError.invalid }
        return try await send("verify", ["token": token])
    }
    static func activate(_ key: String, device: String) async throws -> Grant {
        guard let normalized = clean(key) else { throw ActivationError.invalid }
        let reply = try await send("activate", ["key": normalized, "device": device])
        guard reply.token?.count == 64 else { throw ActivationError.offline }
        return reply
    }

    private static func send(_ path: String, _ fields: [String:String]) async throws -> Grant {
        var request = URLRequest(url: endpoint.appendingPathComponent(path))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(fields)
        let (data, response) = try await client.data(for: request)
        guard let http = response as? HTTPURLResponse, data.count < 4096 else { throw ActivationError.offline }
        if http.statusCode == 429 { throw ActivationError.limited }
        if http.statusCode == 403, let reason = try? JSONDecoder().decode([String:String].self, from: data)["error"] {
            switch reason {
            case "bound": throw ActivationError.bound
            case "expired": throw ActivationError.expired
            case "revoked": throw ActivationError.revoked
            case "invalid": throw ActivationError.invalid
            default: throw ActivationError.offline
            }
        }
        guard http.statusCode == 200, let reply = try? JSONDecoder().decode(Grant.self, from: data),
              reply.server > 0, reply.deadline > reply.server, reply.suffix.count == 6 else { throw ActivationError.offline }
        return reply
    }
}
