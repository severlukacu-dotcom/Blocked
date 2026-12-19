import SwiftUI
import Security

private struct DeviceRecord: Codable {
    var device: String
    var token: String?
    var suffix: String?
    private static var query: [String:Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "QCShield") + ".activation",
         kSecAttrAccount as String: "local-v1"]
    }
    static func read() throws -> DeviceRecord? {
        var params = query
        params[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(params as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data,
              let saved = try? JSONDecoder().decode(DeviceRecord.self, from: data) else { throw ActivationError.storage }
        return saved
    }
    static func prepare() throws -> DeviceRecord {
        if let existing = try read() { return existing }
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, 32, &bytes) == errSecSuccess else { throw ActivationError.storage }
        let fresh = DeviceRecord(device: bytes.map { String(format: "%02x", $0) }.joined())
        try fresh.save()
        return fresh
    }
    func save() throws {
        let values: [String:Any] = [kSecValueData as String: try JSONEncoder().encode(self),
                                   kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        var result = SecItemUpdate(Self.query as CFDictionary, values as CFDictionary)
        if result == errSecItemNotFound {
            result = SecItemAdd(Self.query.merging(values) { _, new in new } as CFDictionary, nil)
        }
        guard result == errSecSuccess else { throw ActivationError.storage }
    }
}

@MainActor
final class LicenseStore: ObservableObject {
    @Published private(set) var grant: Grant?
    @Published private(set) var suffix: String?
    @Published private(set) var checking = false
    @Published var issue: String?
    private(set) var token: String?
    private var until: ContinuousClock.Instant?
    private var nextCheck = ContinuousClock().now
    var unlocked: Bool {
        guard let until = until else { return false }
        return grant != nil && ContinuousClock().now < until
    }
    var label: String {
        if checking { return "Đang kiểm tra…" }
        if unlocked, let end = grant?.end {
            return "Hạn đến " + end.formatted(date: .numeric, time: .shortened)
        }
        return suffix == nil ? "Kích hoạt bằng key" : "Kiểm tra lại key"
    }

    private func accept(_ result: Grant, started: ContinuousClock.Instant) {
        until = started.advanced(by: .seconds(result.validFor))
        nextCheck = started.advanced(by: .seconds(min(60, max(1, result.validFor - 5))))
        issue = nil
        grant = result
    }
    private func reject(_ error: Error, keepExisting: Bool = false) {
        let reason = error as? ActivationError ?? .offline
        issue = reason.localizedDescription
        nextCheck = ContinuousClock().now.advanced(by: .seconds(35))
        if keepExisting && unlocked { return }
        switch reason {
        case .limited, .offline: if unlocked { return }
        default: break
        }
        grant = nil
        until = nil
    }
    func activate(_ code: String) async -> Bool {
        guard !checking else { return false }
        checking = true
        defer { checking = false }
        do {
            var saved = try DeviceRecord.prepare()
            let start = ContinuousClock().now
            let result = try await Activation.activate(code, device: saved.device)
            saved.token = result.token
            saved.suffix = result.suffix
            try saved.save()
            token = saved.token
            suffix = saved.suffix
            accept(result, started: start)
            return unlocked
        } catch { reject(error, keepExisting: true); return false }
    }
    func refresh(force: Bool = false) async {
        guard !checking, force || ContinuousClock().now >= nextCheck else { return }
        do {
            if token == nil {
                let saved = try DeviceRecord.read()
                token = saved?.token
                suffix = saved?.suffix
            }
            guard let token = token else { nextCheck = ContinuousClock().now.advanced(by: .seconds(60)); return }
            checking = true
            defer { checking = false }
            let start = ContinuousClock().now
            let result = try await Activation.verify(token)
            accept(result, started: start)
        } catch { reject(error) }
    }
    #if targetEnvironment(simulator)
    // Only the disposable CI simulator runs this check. No keys or tokens are exported.
    func verifySimulatorStorage() {
        do {
            let saved = try DeviceRecord.prepare()
            try saved.save()
            guard let record = try DeviceRecord.read(), record.device == saved.device,
                  record.device.count == 64 else { throw ActivationError.storage }
            let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            try Data("ok".utf8).write(to: cache.appendingPathComponent("qc-keychain-ok"), options: .atomic)
        } catch { reject(error) }
    }
    #endif

    func forget() {
        guard !checking else { return }
        do {
            var saved = try DeviceRecord.prepare()
            saved.token = nil
            saved.suffix = nil
            try saved.save()
            token = nil
            suffix = nil
            grant = nil
            issue = nil
            until = nil
        } catch { reject(error) }
    }
}
