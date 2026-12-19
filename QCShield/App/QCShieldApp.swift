import SwiftUI
import NetworkExtension
import Combine

@main
struct QCShieldApp: App {
    var body: some Scene {
        WindowGroup { Dashboard() }
    }
}

private struct Dashboard: View {
    @StateObject private var manager = TunnelManager()
    @Environment(\.scenePhase) private var phase
    @State private var confirmStart = false
    @State private var details = false
    private let accent = Color(red: 0.02, green: 0.50, blue: 0.44)

    private var toggle: Binding<Bool> {
        Binding(get: { manager.canStop }, set: { enabled in
            if enabled && manager.editable {
                confirmStart = true
            } else if !enabled && manager.canStop {
                manager.stop()
            }
        })
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    ZStack {
                        LinearGradient(colors: [Color(red: 0.05, green: 0.14, blue: 0.23),
                                                Color(red: 0.02, green: 0.35, blue: 0.34)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                        Circle().stroke(.white.opacity(0.09), lineWidth: 1).frame(width: 202)
                        Circle().fill(.white.opacity(0.07)).frame(width: 150)
                        Image(systemName: (manager.counts?.blocked ?? 0) > 0 ? "checkmark.shield.fill" : "shield")
                            .font(.system(size: 76, weight: .medium))
                            .foregroundStyle(manager.status == .connected ? Color.mint : Color.white)
                    }
                    .frame(height: 224)
                    .accessibilityHidden(true)

                    Toggle(isOn: toggle) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(Policy.title).font(.headline).fixedSize(horizontal: false, vertical: true)
                            Text(manager.label).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.switch)
                    .accessibilityIdentifier("blockMyIPhone")
                    .disabled(manager.busy || (!manager.editable && !manager.canStop))
                    .padding(20)
                }
                .background(Color(uiColor: .secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .shadow(color: .black.opacity(0.06), radius: 12, y: 5)
                .frame(maxWidth: 500)
                .padding(20)
                .frame(maxWidth: .infinity)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("QCShield")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { details = true } label: { Image(systemName: "info.circle") }
                        .accessibilityLabel("Thông tin và quản lý VPN")
                }
            }
            .sheet(isPresented: $details) { HelpView(manager: manager) }
            .refreshable { await manager.refresh() }
            .task { await manager.refresh() }
            .onChange(of: phase) { value in
                if value == .active { Task { await manager.refresh() } }
            }
            .onReceive(NotificationCenter.default.publisher(for: .NEVPNStatusDidChange)) { _ in
                manager.updateStatus()
            }
            .onReceive(Timer.publish(every: 3, on: .main, in: .common).autoconnect()) { _ in
                if phase == .active { manager.updateCounts() }
            }
            .alert("Bật \(Policy.title)?", isPresented: $confirmStart) {
                Button("Hủy", role: .cancel) {}
                Button("Bật cả nhóm") { Task { await manager.start() } }
            } message: {
                Text("Bộ lọc chặn cả tên miền con. Thao tác này có thể làm gián đoạn Tìm, thông báo, đồng bộ iCloud, Chuyển tiếp bảo mật, đăng nhập Apple và VPN khác.")
            }
            .alert("QCShield", isPresented: Binding(get: { manager.message != nil && !details },
                                                    set: { if !$0 { manager.message = nil } })) {
                if !manager.loaded {
                    Button("Thử lại") { Task { await manager.refresh() } }
                }
                Button("Đóng", role: .cancel) {}
            } message: { Text(manager.message ?? "") }
        }
        .tint(accent)
    }
}

private struct HelpView: View {
    @ObservedObject var manager: TunnelManager
    @Environment(\.dismiss) private var dismiss
    @State private var confirmRemove = false

    var body: some View {
        NavigationStack {
            List {
                Section("Kiểm tra DNS") {
                    if manager.needsRestart {
                        Text("Cấu hình cũ đang chạy. Hãy tắt rồi bật lại Block My iPhone ngay trong QCShield.")
                    } else if manager.status == .connected {
                        Text(manager.label)
                        if let counts = manager.counts, counts.writeErrors > 0 {
                            Text("Không gửi được \(counts.writeErrors) phản hồi DNS cho iOS.")
                        }
                        Button(manager.testing ? "Đang kiểm tra…" : "Kiểm tra DNS") {
                            manager.checkDNS()
                        }
                        .disabled(manager.testing)
                        if let result = manager.testResult { Text(result) }
                        Text("Phép thử dùng một tên miền con ngẫu nhiên và đối chiếu phản hồi với tiện ích VPN. Nếu truy vấn đi ngoài VPN, DNS của mạng có thể nhận tên thử. Bộ đếm không tính truy vấn thử.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Bật Block My iPhone trên màn hình chính, sau đó quay lại để kiểm tra.")
                    }
                }
                Section("Khi bật") {
                    Text("Một công tắc điều khiển toàn bộ nhóm lọc DNS. iOS sẽ yêu cầu quyền thêm cấu hình VPN cục bộ. Bộ lọc có thể ảnh hưởng tới thông báo, Tìm, iCloud, đăng nhập Apple và cập nhật.")
                    Text("Bộ lọc xử lý cả tên miền con ở ngay trên thiết bị. QCShield chỉ đếm phản hồi trong phiên, không lưu lịch sử truy vấn.")
                }
                Section("Giới hạn") {
                    Text("Bộ đếm ghi nhận các phản hồi chặn mà tiện ích gửi cho iOS. DNS riêng, IP trực tiếp, kết quả lưu đệm, kết nối cũ và một số dịch vụ hệ thống có thể không qua bộ lọc. Lọc DNS không tắt tính năng Tìm.")
                }
                Section("Khôi phục kết nối") {
                    Text("Tắt công tắc trên màn hình chính hoặc tắt VPN trong Cài đặt, rồi mở lại ứng dụng bị ảnh hưởng. Bạn có thể gỡ cấu hình sau khi VPN đã tắt.")
                    if manager.installed {
                        Button("Gỡ cấu hình VPN QCShield", role: .destructive) { confirmRemove = true }
                            .disabled(!manager.editable)
                    }
                }
            }
            .navigationTitle("Thông tin")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Xong") { dismiss() } } }
            .alert("Gỡ cấu hình QCShield?", isPresented: $confirmRemove) {
                Button("Hủy", role: .cancel) {}
                Button("Gỡ", role: .destructive) {
                    dismiss()
                    Task { await manager.remove() }
                }
            }
        }
    }
}
