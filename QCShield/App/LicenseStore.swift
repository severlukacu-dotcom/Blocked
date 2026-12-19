import SwiftUI
import Security
import CryptoKit
import Darwin
import UIKit

private func digest(_ text: String) -> String {
    SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
}

// This marker belongs to a particular installation. A missing marker requires
// entering the key again, while the app-scoped device secret stays in Keychain.
private enum InstallMarker {
    static func read() throws -> String {
        var file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("QCShield/install-v1")
        if FileManager.default.fileExists(atPath: file.path) {
            let saved = try String(contentsOf: file, encoding: .utf8)
            guard saved.count == 64 else { throw ActivationError.storage }
            return saved
        }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let marker = digest(UUID().uuidString + UUID().uuidString)
        try Data(marker.utf8).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try file.setResourceValues(values)
        return marker
    }
}


private struct DeviceRecord: Codable {
    var device: String
    var token: String?
    var suffix: String?
    var installTag: String?
    var lastDeadline: Int?
    var lastState: String?
    var limit: Int?
    var uid: String { String(digest(device).prefix(24)).uppercased() }
    mutating func clearSession() {
        suffix = nil
        token = nil
        lastDeadline = nil
        lastState = nil
        limit = nil
    }
    mutating func checkInstall(_ marker: String) throws -> Bool {
        guard let old = installTag, old != digest(marker) else { return false }
        clearSession()
        installTag = digest(marker)
        try save()
        return true
    }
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
    @Published private(set) var uid = ""
    @Published private(set) var checking = false
    @Published private(set) var needsRegistration = false
    @Published private(set) var cached = ""
    @Published var issue: String?
    private(set) var token: String?
    private var device: DeviceRecord?
    private var until: ContinuousClock.Instant?
    private var checkedAt = ContinuousClock().now
    private var nextCheck = ContinuousClock().now
    private var marker = ""
    let model: String
    let os: String

    init() {
        var system = utsname()
        uname(&system)
        var raw = withUnsafeBytes(of: &system.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        #if targetEnvironment(simulator)
        raw = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] ?? raw
        #endif
        model = HardwareName.model(raw)
        let family = UIDevice.current.userInterfaceIdiom == .pad ? "iPadOS " : "iOS "
        os = family + UIDevice.current.systemVersion
    }

    var unlocked: Bool {
        guard let until = until else { return false }
        return grant != nil && ContinuousClock().now < until
    }
    var remaining: Int {
        guard let g = grant else { return 0 }
        return max(0, g.deadline - g.server - Int(checkedAt.duration(to: ContinuousClock().now).components.seconds))
    }
    var label: String {
        if unlocked, let end = grant?.end { return "Hạn đến " + end.formatted(date: .numeric, time: .shortened) }
        if !cached.isEmpty { return cached }
        if checking { return "Đang kiểm tra…" }
        return suffix == nil ? "Kích hoạt bằng key" : "Kiểm tra lại key"
    }

    private func load() throws {
        guard device == nil else { return }
        marker = try InstallMarker.read()
        var record = try DeviceRecord.prepare()
        if try record.checkInstall(marker) {
            issue = "Ứng dụng đã được cài lại. Nhập key cũ để tiếp tục thời gian còn lại."
        }
        uid = record.uid
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-PreviewDashboard") { uid = "DEMO-UID-THIET-BI" }
        #endif
        suffix = record.suffix
        token = record.token
        needsRegistration = record.token != nil && record.installTag == nil
        device = record
        if let state = record.lastState, state != "active" {
            cached = state
        } else if let deadline = record.lastDeadline {
            let end = Date(timeIntervalSince1970: Double(deadline))
            cached = end < Date() ? "Hạn cũ đã qua · Đang kiểm tra" :
                "Hạn đã lưu " + end.formatted(date: .numeric, time: .shortened)
        }
    }

    private func cacheState(_ value: String, _ result: Grant? = nil) {
        guard var saved = device, saved.token != nil else { return }
        let end = result?.deadline ?? saved.lastDeadline
        let limit = result?.deviceLimit ?? saved.limit
        guard saved.lastState != value || saved.lastDeadline != end || saved.limit != limit else { return }
        saved.lastState = value
        saved.lastDeadline = end
        saved.limit = limit
        if (try? saved.save()) != nil { device = saved }
    }

    private func accept(_ result: Grant, started: ContinuousClock.Instant) {
        checkedAt = started
        until = started.advanced(by: .seconds(result.validFor))
        nextCheck = started.advanced(by: .seconds(min(60, max(1, result.validFor - 5))))
        issue = nil
        cached = ""
        grant = result
        cacheState("active", result)
    }
    private func reject(_ error: Error, attempt: Bool = false) {
        let reason = error as? ActivationError ?? .offline
        issue = reason.localizedDescription
        nextCheck = ContinuousClock().now.advanced(by: .seconds(35))
        if attempt && token != nil { return }
        switch reason {
        case .limited, .offline:
            if unlocked { return }
            cached = "Chưa xác thực được"
        case .expired: cached = "Đã hết hạn"
        case .revoked: cached = "Đã thu hồi"
        case .blocked: cached = "Thiết bị đã bị khóa"
        default: cached = token != nil ? "Cần kích hoạt lại" : ""
        }
        if !cached.isEmpty && reason != .limited && reason != .offline { cacheState(cached) }
        grant = nil
        until = nil
    }

    // A 1.7 owner can enroll the already bound device without retyping the key.
    func activate(_ code: String? = nil) async -> Bool {
        guard !checking else { return false }
        checking = true
        defer { checking = false }
        do {
            try load()
            guard var saved = device else { throw ActivationError.storage }
            let start = ContinuousClock().now
            let result = try await Activation.activate(key: code, previous: code == nil ? saved.token : nil,
                device: saved.device, installation: marker, model: model, os: os)
            guard result.uid?.uppercased() == saved.uid, result.deviceLimit != nil else { throw ActivationError.offline }
            saved.token = result.token
            saved.suffix = result.suffix
            saved.installTag = digest(marker)
            saved.lastDeadline = result.deadline
            saved.limit = result.deviceLimit
            saved.lastState = "active"
            try saved.save()
            device = saved
            token = saved.token
            suffix = saved.suffix
            needsRegistration = false
            accept(result, started: start)
            return unlocked
        } catch { reject(error, attempt: true); return false }
    }

    func refresh(force: Bool = false) async {
        guard !checking, force || ContinuousClock().now >= nextCheck else { return }
        do {
            try load()
            guard let token = token else { nextCheck = ContinuousClock().now.advanced(by: .seconds(60)); return }
            checking = true
            defer { checking = false }
            let start = ContinuousClock().now
            let result = try await Activation.verify(token)
            accept(result, started: start)
        } catch { reject(error) }
    }

    #if targetEnvironment(simulator)
    func verifySimulatorStorage() {
        do {
            var saved = try DeviceRecord.prepare()
            let original = saved
            let install = try InstallMarker.read()
            let stable = try InstallMarker.read()
            guard install == stable else { throw ActivationError.storage }
            saved.installTag = digest(install)
            saved.token = "local-test-only"
            saved.suffix = "ABCDEF"
            try saved.save()
            guard var record = try DeviceRecord.read(), record.uid == saved.uid, record.uid.count == 24,
                  record.device == saved.device, record.device.count == 64 else { throw ActivationError.storage }
            let same = try record.checkInstall(install)
            let changed = try record.checkInstall(UUID().uuidString)
            guard !same, changed, record.token == nil, record.device == saved.device else { throw ActivationError.storage }
            try original.save()
            let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            try Data("ok".utf8).write(to: cache.appendingPathComponent("qc-keychain-ok"), options: .atomic)
        } catch { reject(error) }
    }
    #endif

    func forget() {
        guard !checking else { return }
        do {
            try load()
            guard var saved = device else { return }
            saved.clearSession()
            try saved.save()
            device = saved
            needsRegistration = false
            token = nil
            suffix = nil
            grant = nil
            issue = nil
            until = nil
            cached = ""
        } catch { reject(error) }
    }
}
