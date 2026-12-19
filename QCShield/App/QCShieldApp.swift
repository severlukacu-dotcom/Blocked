import SwiftUI
import NetworkExtension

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
                        Image(systemName: manager.status == .connected ? "checkmark.shield.fill" : "shield")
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
            .alert("Bật \(Policy.title)?", isPresented: $confirmStart) {
                Button("Hủy", role: .cancel) {}
                Button("Bật") { Task { await manager.start() } }
            } message: {
                Text("VPN cục bộ có thể làm gián đoạn thông báo, Tìm, iCloud, đăng nhập Apple, cập nhật và VPN khác. Các truy vấn tên miền con được phép có thể được gửi tới Cloudflare qua HTTPS.")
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
                Section("Khi bật") {
                    Text("Một công tắc điều khiển toàn bộ nhóm lọc DNS. iOS sẽ yêu cầu quyền thêm cấu hình VPN cục bộ. Bộ lọc có thể ảnh hưởng tới thông báo, Tìm, iCloud, đăng nhập Apple và cập nhật.")
                    Text("QCShield không ghi lịch sử truy vấn. Cloudflare có thể nhận tên miền con được phép cùng địa chỉ IP của bạn khi phân giải qua HTTPS.")
                }
                Section("Giới hạn") {
                    Text("Trạng thái kết nối chỉ cho biết VPN đang chạy. DNS riêng, IP trực tiếp, kết quả lưu đệm và một số dịch vụ hệ thống có thể không qua VPN.")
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
