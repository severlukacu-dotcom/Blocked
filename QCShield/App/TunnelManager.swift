import SwiftUI
import NetworkExtension

@MainActor
final class TunnelManager: ObservableObject {
    @Published var policy = Policy()
    @Published private(set) var status: NEVPNStatus = .invalid
    @Published private(set) var busy = false
    @Published private(set) var loaded = false
    @Published private(set) var installed = false
    @Published var message: String?
    private var current: NETunnelProviderManager?
    private var extensionID: String { (Bundle.main.bundleIdentifier ?? "") + ".Tunnel" }
    private var didRestore = false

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
        case .connected: return "Đang lọc DNS"
        case .connecting, .reasserting: return "Đang kết nối…"
        case .disconnecting: return "Đang tắt…"
        default: return "Bộ lọc đang tắt"
        }
    }

    func updateStatus() {
        status = current?.connection.status ?? .invalid
    }

    private func fetch() async throws -> NETunnelProviderManager? {
        let list = try await NETunnelProviderManager.loadAllFromPreferences()
        return list.first {
            ($0.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier == extensionID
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
            if !didRestore || canStop,
               let proto = current?.protocolConfiguration as? NETunnelProviderProtocol,
               let saved = Policy(proto.providerConfiguration) {
                policy = saved
            }
            didRestore = true
            loaded = true
        } catch {
            loaded = false
            message = "Không đọc được cấu hình VPN. Kiểm tra chữ ký và quyền Network Extension.\n\(error.localizedDescription)"
        }
    }

    func start() async {
        guard editable, !policy.selected.isEmpty else { return }
        busy = true
        defer { busy = false; updateStatus() }
        do {
            let manager = try await fetch() ?? NETunnelProviderManager()
            current = manager
            guard [.invalid, .disconnected].contains(manager.connection.status) else { return }
            let proto = NETunnelProviderProtocol()
            proto.providerBundleIdentifier = extensionID
            proto.serverAddress = "QCShield DNS"
            proto.providerConfiguration = policy.configuration
            proto.disconnectOnSleep = false
            manager.protocolConfiguration = proto
            manager.localizedDescription = "QCShield"
            manager.isOnDemandEnabled = false
            manager.isEnabled = true
            try await manager.saveToPreferences()
            installed = true
            try await manager.loadFromPreferences()
            try manager.connection.startVPNTunnel()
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
