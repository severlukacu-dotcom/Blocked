import SwiftUI
import NetworkExtension
import Darwin

@MainActor
final class TunnelManager: ObservableObject {
    @Published private(set) var status: NEVPNStatus = .invalid
    @Published private(set) var busy = false
    @Published private(set) var loaded = false
    @Published private(set) var installed = false
    @Published var message: String?
    @Published private(set) var counts: DNSStats?
    @Published private(set) var needsRestart = false
    @Published private(set) var testing = false
    @Published private(set) var testResult: String?
    private var testID: UUID?
    private var current: NETunnelProviderManager?
    private var extensionID: String { (Bundle.main.bundleIdentifier ?? "") + ".Tunnel" }

    var editable: Bool {
        loaded && !busy && (status == .disconnected || status == .invalid)
    }
    var canStop: Bool {
        status == .connected || status == .connecting || status == .reasserting
    }
    var label: String {
        if busy { return "Đang cập nhật…" }
        if !loaded { return "Chưa đọc cấu hình" }
        switch status {
        case .connected:
            if needsRestart { return "Cấu hình cũ · Tắt rồi bật lại" }
            guard let counts = counts else { return "VPN đã bật · Chưa đọc được bộ đếm" }
            if counts.writeErrors > 0 { return "Có lỗi phản hồi DNS · Xem thông tin" }
            if counts.blocked == 0 { return "VPN đã bật · Chưa ghi nhận truy vấn bị chặn" }
            return "Đã chặn \(counts.blocked) truy vấn DNS"
        case .connecting, .reasserting: return "Đang kết nối…"
        case .disconnecting: return "Đang tắt…"
        default: return "Bộ lọc đang tắt"
        }
    }

    func updateStatus() {
        status = current?.connection.status ?? .invalid
        let proto = current?.protocolConfiguration as? NETunnelProviderProtocol
        needsRestart = canStop && !Policy.isCurrent(proto?.providerConfiguration)
        if status != .connected || needsRestart {
            counts = nil
            testID = nil
            testing = false
            testResult = nil
        } else {
            updateCounts()
        }
    }

    private func fetch() async throws -> NETunnelProviderManager? {
        let list = try await NETunnelProviderManager.loadAllFromPreferences()
        let own = list.filter {
            ($0.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier == extensionID
        }
        return own.first { [.connected, .connecting, .reasserting].contains($0.connection.status) } ?? own.first
    }

    private func request(_ data: Data, completion: @escaping (DNSStats?) -> Void) {
        guard status == .connected, !needsRestart,
              let session = current?.connection as? NETunnelProviderSession else {
            completion(nil)
            return
        }
        do {
            try session.sendProviderMessage(data) { [weak self, weak session] reply in
                Task { @MainActor in
                    guard let self = self, let session = session,
                          session === self.current?.connection, self.status == .connected else { return }
                    let snapshot = reply.flatMap { try? JSONDecoder().decode(DNSStats.self, from: $0) }
                    self.counts = snapshot
                    completion(snapshot)
                }
            }
        } catch {
            counts = nil
            completion(nil)
        }
    }

    func updateCounts() {
        guard status == .connected, !needsRestart, !testing else { return }
        request(DNSStats.snapshot) { _ in }
    }

    private func finishTest(_ id: UUID, _ result: String) {
        guard testID == id else { return }
        testResult = result
        testID = nil
        testing = false
    }

    func checkDNS() {
        guard status == .connected, !needsRestart, !testing else { return }
        let id = UUID()
        testID = id
        testing = true
        testResult = nil
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            self?.finishTest(id, "Kiểm tra quá thời gian. Thử tắt rồi bật lại trong QCShield.")
        }
        request(DNSStats.beginTest) { [weak self] snapshot in
            guard let self = self, self.testID == id else { return }
            guard let name = snapshot?.testName else {
                self.finishTest(id, "Chưa liên lạc được với tiện ích VPN. Hãy tắt rồi bật lại trong QCShield.")
                return
            }
            // Ask the iOS resolver, without opening a connection. A DNS error
            // alone cannot prove the tunnel handled this unique query.
            Task {
                let result = await Task.detached(priority: .userInitiated) {
                    var list: UnsafeMutablePointer<addrinfo>?
                    let code = getaddrinfo(name + ".", nil, nil, &list)
                    if let list = list { freeaddrinfo(list) }
                    return code
                }.value
                guard self.testID == id else { return }
                self.request(DNSStats.snapshot) { [weak self] after in
                    guard let self = self else { return }
                    let received = after?.testName == name && after?.testAnswered == true
                    if received && result == EAI_NONAME {
                        self.finishTest(id, "Đã chặn truy vấn thử qua DNS của iOS. Một số dịch vụ vẫn có thể dùng kết nối đã mở hoặc đường mạng khác.")
                    } else if !received {
                        self.finishTest(id, "Tiện ích chưa xác nhận chặn truy vấn thử. Tắt rồi bật lại trong QCShield và kiểm tra cấu hình DNS hoặc VPN khác.")
                    } else {
                        self.finishTest(id, "Tiện ích đã trả lời nhưng iOS chưa xác nhận kết quả chặn. Hãy kiểm tra DNS riêng và thử lại.")
                    }
                }
            }
        }
    }

    func refresh() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            current = try await fetch()
            installed = current != nil
            updateStatus()
            loaded = true
        } catch {
            loaded = false
            message = "Không đọc được cấu hình VPN. Kiểm tra chữ ký và quyền Network Extension.\n\(error.localizedDescription)"
        }
    }

    func start(limit: SessionLimit = .unlimited) async {
        guard editable else { return }
        busy = true
        defer { busy = false; updateStatus() }
        do {
            let manager = try await fetch() ?? NETunnelProviderManager()
            current = manager
            guard [.invalid, .disconnected].contains(manager.connection.status) else { return }
            let proto = NETunnelProviderProtocol()
            proto.providerBundleIdentifier = extensionID
            proto.serverAddress = "QCShield DNS"
            proto.providerConfiguration = Policy.configuration
            proto.disconnectOnSleep = false
            manager.protocolConfiguration = proto
            manager.localizedDescription = Policy.title
            manager.isOnDemandEnabled = false
            manager.isEnabled = true
            try await manager.saveToPreferences()
            installed = true
            try await manager.loadFromPreferences()
            if limit == .unlimited {
                try manager.connection.startVPNTunnel()
            } else {
                try manager.connection.startVPNTunnel(options: [
                    SessionLimit.option: NSNumber(value: limit.rawValue)
                ])
            }
        } catch {
            message = "Không bật được bộ lọc. Hãy cấp quyền VPN và kiểm tra chữ ký của app cùng tiện ích Tunnel.\n\(error.localizedDescription)"
        }
    }

    func stop() {
        current?.connection.stopVPNTunnel()
        updateStatus()
    }

    func remove() async {
        guard editable, let manager = current else { return }
        busy = true
        defer { busy = false }
        do {
            try await manager.removeFromPreferences()
            current = nil
            installed = false
            updateStatus()
        } catch {
            message = "Không gỡ được cấu hình QCShield.\n\(error.localizedDescription)"
        }
    }
}
