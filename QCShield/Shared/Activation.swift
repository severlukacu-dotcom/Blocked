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
    let privacyZones: [String]
    let protected: Bool
    init(_ allowed: RuleBook) {
        domains = allowed.active
        privacyZones = allowed.privacy.active
        // The fallback covers all filters that can run without an activation.
        personal = Array(Set(allowed.personal.filter(\.enabled).flatMap(\.selected)).union(privacyZones)).sorted()
        protected = allowed.builtIn?.enabled == true
    }
    var configuration: [String: Any] {
        var config = Policy.configuration(for: domains)
        config["requiresActivation"] = protected
        config["personal"] = personal
        config["privacyZones"] = privacyZones
        return config
    }
}

enum ActivationError: Error, LocalizedError {
    case invalid, bound, full, blocked, expired, revoked, offline, storage, limited
    var errorDescription: String? {
        switch self {
        case .invalid: return "Key không hợp lệ hoặc đã được cấp lại."
        case .bound: return "Key chỉ dùng cho một máy và đã gắn với UID khác. Liên hệ quản trị viên để chuyển máy."
        case .blocked: return "Quản trị viên đã khóa thiết bị này trên key."
        case .full: return "Key đã đủ số máy cho phép. Liên hệ quản trị viên để kiểm tra các UID."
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
    var deviceLimit: Int? = nil
    var uid: String? = nil
    var registered: Int? = nil
    var registeredAt: Date? {
        guard let registered = registered, registered > 0, registered <= server else { return nil }
        return Date(timeIntervalSince1970: Double(registered))
    }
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
    static func activate(key: String?, previous: String?, device: String, installation: String,
                         model: String, os: String) async throws -> Grant {
        var fields = ["device": device, "install": installation, "model": model, "os": os]
        if let key = key, let normalized = clean(key) { fields["key"] = normalized }
        else if let previous = previous { fields["previous"] = previous }
        else { throw ActivationError.invalid }
        let reply = try await send("activate", fields)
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
            case "full": throw ActivationError.full
            case "blocked": throw ActivationError.blocked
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

/// Server time controls access. Only the display ticks, without a request each second.
enum KeyClock {
    static func format(_ seconds: Int) -> String {
        guard seconds > 0 else { return "Đã hết hạn" }
        let clock = String(format: "%02d:%02d:%02d", seconds / 3600 % 24, seconds / 60 % 60, seconds % 60)
        return seconds >= 86400 ? "\(seconds / 86400) ngày \(clock)" : clock
    }
}

enum HardwareName {
    static let names: [String:String] = [
        "iPhone10,1":"iPhone 8", "iPhone10,4":"iPhone 8", "iPhone10,2":"iPhone 8 Plus", "iPhone10,5":"iPhone 8 Plus",
        "iPhone10,3":"iPhone X", "iPhone10,6":"iPhone X", "iPhone11,2":"iPhone XS",
        "iPhone11,4":"iPhone XS Max", "iPhone11,6":"iPhone XS Max", "iPhone11,8":"iPhone XR",
        "iPhone12,1":"iPhone 11", "iPhone12,3":"iPhone 11 Pro", "iPhone12,5":"iPhone 11 Pro Max",
        "iPhone12,8":"iPhone SE (2020)", "iPhone13,1":"iPhone 12 mini", "iPhone13,2":"iPhone 12",
        "iPhone13,3":"iPhone 12 Pro", "iPhone13,4":"iPhone 12 Pro Max", "iPhone14,2":"iPhone 13 Pro",
        "iPhone14,3":"iPhone 13 Pro Max", "iPhone14,4":"iPhone 13 mini", "iPhone14,5":"iPhone 13",
        "iPhone14,6":"iPhone SE (2022)", "iPhone14,7":"iPhone 14", "iPhone14,8":"iPhone 14 Plus",
        "iPhone15,2":"iPhone 14 Pro", "iPhone15,3":"iPhone 14 Pro Max", "iPhone15,4":"iPhone 15",
        "iPhone15,5":"iPhone 15 Plus", "iPhone16,1":"iPhone 15 Pro", "iPhone16,2":"iPhone 15 Pro Max",
        "iPhone17,1":"iPhone 16 Pro", "iPhone17,2":"iPhone 16 Pro Max", "iPhone17,3":"iPhone 16",
        "iPhone17,4":"iPhone 16 Plus", "iPhone17,5":"iPhone 16e", "iPhone18,1":"iPhone 17 Pro",
        "iPhone18,2":"iPhone 17 Pro Max", "iPhone18,3":"iPhone 17", "iPhone18,4":"iPhone Air"
    ]
    static func model(_ raw: String) -> String { names[raw] ?? raw }
}

// A short online authorization and the paid-through date are different.
// During a missed refresh only personal rules may be used. Both deadlines
// advance while the phone is locked and are independent of wall-clock edits.
struct TunnelLease {
    enum Phase: Equatable { case active, awaitingVerification, ended }
    let renewBy: ContinuousClock.Instant
    let expires: ContinuousClock.Instant

    init(_ grant: Grant, started: ContinuousClock.Instant) {
        renewBy = started.advanced(by: .seconds(grant.validFor))
        expires = started.advanced(by: .seconds(max(0, grant.deadline - grant.server)))
    }
    func phase(at time: ContinuousClock.Instant) -> Phase {
        if time >= expires { return .ended }
        return time >= renewBy ? .awaitingVerification : .active
    }
    static func retryDelay(_ error: ActivationError) -> Int? {
        switch error {
        case .offline: return 12
        case .limited: return 60
        default: return nil
        }
    }
}
