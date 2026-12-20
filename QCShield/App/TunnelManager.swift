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
    @Published private(set) var readings = CounterReadings()
    var counts: DNSStats? { readings.value }
    var counterStale: Bool { readings.failures > 0 }
    var counterText: String {
        if let counts = counts { return counts.blocked.formatted() }
        if status == .connected || status == .reasserting { return counterStale ? "Chờ" : "…" }
        return "0"
    }
    var pausedPreset: Bool { counts?.waitingForKey == true || counts?.presetEnded == true }
    var onlyWaiting: Bool { pausedPreset && (saved?["personal"] as? [String] ?? []).isEmpty }
    private var activeSession: NETunnelProviderSession?
    private var sessionEpoch = UUID()
    private var readTimeout: Task<Void, Never>?
    private var retryRead: Task<Void, Never>?
    private var connectionDate: Date?
    private var lastReload: Date?
    @Published private(set) var needsRestart = false
    @Published private(set) var applied: [String] = []

    private var saved: [String: Any]? {
        (current?.protocolConfiguration as? NETunnelProviderProtocol)?.providerConfiguration
    }
    var runningPreset: Bool {
        canStop && saved?["requiresActivation"] as? Bool == true && counts?.presetEnded != true
    }
    func hasPendingPrivacy(_ settings: FilterPreferences) -> Bool {
        canStop && (needsRestart || (saved?["privacyZones"] as? [String] ?? []) != settings.active)
    }
    func hasChanges(_ selection: FilterSelection) -> Bool {
        let active = counts?.presetEnded == true ? saved?["personal"] as? [String] ?? [] : applied
        return canStop && (needsRestart || active != selection.domains ||
            (saved?["privacyZones"] as? [String] ?? []) != selection.privacyZones || runningPreset != selection.protected ||
            (selection.protected && saved?["personal"] as? [String] != selection.personal))
    }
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
            if needsRestart { return "Cấu hình cũ · Cần áp dụng lại" }
            if counts?.presetEnded == true {
                return onlyWaiting ? "Key không còn hiệu lực. VPN đang bật nhưng đã dừng lọc." : "Phiên key đã kết thúc. Đang lọc theo các quy tắc không cần key."
            }
            if counts?.waitingForKey == true {
                return onlyWaiting ? "Tạm dừng lọc. VPN đang tự xác thực lại key." : "Đang dùng quy tắc không cần key và tự xác thực lại."
            }
            if counterStale {
                return counts == nil ? "Đang kết nối lại bộ đếm. Vào Công cụ để thử lại." : "Đang cập nhật lại. Số hiển thị là lần đọc thành công gần nhất."
            }
            guard let counts = counts else { return "Đang đồng bộ bộ đếm…" }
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
        let selected = proto?.providerConfiguration?["domains"] as? [String] ?? []
        applied = canStop ? selected.sorted() : []
        if status == .reasserting && !needsRestart {
            cancelRequest()
            testID = nil
            testing = false
        } else if status != .connected || needsRestart {
            resetReadings()
        } else {
            let date = current?.connection.connectedDate
            if let previous = connectionDate, let date = date, abs(previous.timeIntervalSince(date)) > 1 { resetReadings() }
            if let date = date { connectionDate = date }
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

    private func cancelRequest() {
        readTimeout?.cancel()
        readTimeout = nil
        retryRead?.cancel()
        retryRead = nil
        activeSession = nil
        readings.invalidate()
    }

    private func resetReadings() {
        cancelRequest()
        readings = CounterReadings()
        sessionEpoch = UUID()
        connectionDate = nil
        lastReload = nil
        testID = nil
        testing = false
        testResult = nil
    }

    private func request(_ data: Data, completion: @escaping (DNSStats?) -> Void) {
        guard status == .connected, !needsRestart else { completion(nil); return }
        cancelRequest()
        let ticket = readings.begin()
        // Keep the exact session alive until a reply or timeout. NetworkExtension
        // may vend another wrapper when the preferences are refreshed.
        activeSession = current?.connection as? NETunnelProviderSession
        let finish: @MainActor (Data?) -> Void = { [weak self] reply in
            guard let self = self, self.readings.pending == ticket else { return }
            self.readTimeout?.cancel()
            self.readTimeout = nil
            self.activeSession = nil
            guard self.status == .connected, self.current?.connection.status == .connected else {
                self.readings.invalidate()
                self.updateStatus()
                return
            }
            if let previous = self.connectionDate, let date = self.current?.connection.connectedDate, abs(previous.timeIntervalSince(date)) > 1 {
                self.updateStatus()
                return
            }
            let valid = self.readings.accept(reply, ticket: ticket)
            completion(valid ? self.counts : nil)
            if !valid { self.recoverCounter() }
        }
        guard let session = activeSession else { finish(nil); return }
        readTimeout = Task {
            do { try await Task.sleep(nanoseconds: 2_000_000_000) } catch { return }
            finish(nil)
        }
        do {
            try session.sendProviderMessage(data) { reply in
                Task { @MainActor in finish(reply) }
            }
        } catch { finish(nil) }
    }

    // Keep last good data on transient IPC failures. Retry once quickly, then
    // reload the live manager without disconnecting or rewriting the profile.
    private func recoverCounter(manual: Bool = false) {
        let epoch = sessionEpoch
        retryRead?.cancel()
        let reload = manual || (readings.failures >= 2 && (lastReload?.timeIntervalSinceNow ?? -20) <= -15)
        guard reload || readings.failures == 1 else { retryRead = nil; return }
        retryRead = Task { [weak self] in
            if !manual {
                do { try await Task.sleep(nanoseconds: 450_000_000) } catch { return }
            }
            guard let self = self, self.sessionEpoch == epoch, !Task.isCancelled else { return }
            if reload && !self.busy {
                self.lastReload = Date()
                let manager = try? await self.fetch()
                guard self.sessionEpoch == epoch, !Task.isCancelled else { return }
                if let manager = manager, manager.connection.status == .connected,
                   self.status == .connected, !self.busy {
                    self.current = manager
                }
            }
            self.retryRead = nil
            self.updateStatus()
        }
    }

    func refreshCounter() {
        guard status == .connected, !needsRestart, !testing, !busy else { return }
        cancelRequest()
        recoverCounter(manual: true)
    }

    func updateCounts() {
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-PreviewDashboard") { return }
        #endif
        guard status == .connected, !needsRestart, !testing, readings.pending == nil, retryRead == nil else { return }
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
        guard !onlyWaiting else { return }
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
                self.finishTest(id, "Không tạo được truy vấn thử. Kiểm tra VPN và bảo đảm danh sách có tên miền đủ ngắn.")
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
        #if targetEnvironment(simulator)
        // Simulators can show and edit the offline library without VPN permissions.
        if ProcessInfo.processInfo.arguments.contains("-PreviewDashboard") {
            // Exercise the provider wire format on the disposable simulator.
            if ProcessInfo.processInfo.arguments.contains("-PreviewTools") {
                var sample = DNSStats()
                for _ in 0..<7 { sample.record(host: "example.org", blocked: true, written: true) }
                var reader = CounterReadings()
                let ticket = reader.begin()
                precondition(reader.accept(sample.reply(to: DNSStats.snapshot, policy: nil), ticket: ticket))
                precondition(reader.value?.blocked == 7)
                readings = reader
                status = .connected
                applied = ["example.org", "news.example.net"]
            }
            loaded = true
            return
        }
        #endif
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

    func start(selection: FilterSelection, token: String?) async {
        guard loaded, !busy, editable || status == .connected else { return }
        let configuration = selection.configuration
        guard Policy(configuration) != nil else {
            message = "Hãy chọn ít nhất một tên miền hợp lệ."
            return
        }
        busy = true
        defer { busy = false; updateStatus() }
        do {
            if selection.protected {
                guard let token = token else { message = "Hãy kích hoạt Block My iPhone."; return }
                do { _ = try await Activation.verify(token) }
                catch { message = (error as? ActivationError ?? .offline).localizedDescription; return }
            }
            let manager = try await fetch() ?? NETunnelProviderManager()
            resetReadings()
            current = manager
            if manager.connection.status == .connected {
                manager.connection.stopVPNTunnel()
                for _ in 0..<60 {
                    if [.invalid, .disconnected].contains(manager.connection.status) { break }
                    try await Task.sleep(nanoseconds: 150_000_000)
                }
            }
            guard [.invalid, .disconnected].contains(manager.connection.status) else {
                message = "VPN đang chuyển trạng thái. Hãy chờ vài giây rồi thử lại."
                return
            }
            let proto = NETunnelProviderProtocol()
            proto.providerBundleIdentifier = extensionID
            proto.serverAddress = "QCShield DNS"
            proto.providerConfiguration = configuration
            proto.disconnectOnSleep = false
            manager.protocolConfiguration = proto
            manager.localizedDescription = "QCShield"
            manager.isOnDemandEnabled = false
            manager.isEnabled = true
            try await manager.saveToPreferences()
            installed = true
            try await manager.loadFromPreferences()
            if selection.protected, let token = token {
                guard let session = manager.connection as? NETunnelProviderSession else {
                    message = "Không thể khởi tạo phiên xác thực."
                    return
                }
                try session.startTunnel(options: ["qcGrant": token as NSString])
            } else {
                try manager.connection.startVPNTunnel()
            }
        } catch {
            message = "Không bật được bộ lọc. Hãy cấp quyền VPN và kiểm tra chữ ký của app cùng tiện ích Tunnel.\n\(error.localizedDescription)"
        }
    }

    func stop() {
        cancelRequest()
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
