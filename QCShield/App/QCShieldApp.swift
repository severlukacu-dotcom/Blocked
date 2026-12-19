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
    @State private var confirmRemove = false
    @State private var details = false
    private let accent = Color(red: 0.02, green: 0.48, blue: 0.43)
    private var count: Int { manager.policy.selected.count }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    control
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                } footer: {
                    Text(manager.canStop ? "Tắt bộ lọc để chỉnh sửa. Bạn cũng có thể tắt VPN trong Cài đặt." :
                        "VPN cục bộ chỉ nhận các truy vấn DNS thuộc phạm vi đã chọn. Bật VPN này có thể ngắt VPN khác.")
                }
                Section {
                    Toggle("Chặn cả tên miền con", isOn: $manager.policy.subdomains)
                        .disabled(!manager.editable)
                } header: {
                    Text("Phạm vi")
                } footer: {
                    Text(manager.policy.subdomains
                         ? "Chặn cả những tên nằm dưới tên miền đã chọn. Ví dụ, chọn icloud.com sẽ chặn cả www.icloud.com."
                         : "Chỉ chặn tên khớp chính xác. Nếu iOS gửi kèm truy vấn cho tên miền con được phép, tiện ích dùng DNS qua HTTPS của Cloudflare để phân giải chúng.")
                }
                Section {
                    ForEach(Policy.all, id: \.self) { name in
                        domainRow(name)
                    }
                } header: {
                    HStack {
                        Text("Tên miền (\(count)/\(Policy.all.count))")
                        Spacer()
                        Button(count == Policy.all.count ? "Bỏ chọn" : "Chọn hết") {
                            manager.policy.selected = count == Policy.all.count ? [] : Set(Policy.all)
                        }
                        .textCase(nil)
                        .disabled(!manager.editable)
                    }
                } footer: {
                    Text("Các thay đổi được lưu khi bạn cho phép cấu hình VPN. Kết nối có sẵn và ứng dụng dùng DNS riêng có thể đi ngoài bộ lọc.")
                }
                if manager.installed {
                    Section {
                        Button("Gỡ cấu hình VPN QCShield", role: .destructive) { confirmRemove = true }
                            .disabled(!manager.editable)
                    }
                }
            }
            .navigationTitle("QCShield")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { details = true } label: { Image(systemName: "info.circle") }
                        .accessibilityLabel("Cách hoạt động và khôi phục")
                }
            }
            .sheet(isPresented: $details) { HelpView() }
            .refreshable { await manager.refresh() }
            .task { await manager.refresh() }
            .onChange(of: phase) { value in
                if value == .active { Task { await manager.refresh() } }
            }
            .onReceive(NotificationCenter.default.publisher(for: .NEVPNStatusDidChange)) { _ in
                manager.updateStatus()
            }
            .alert("Bật bộ lọc DNS?", isPresented: $confirmStart) {
                Button("Hủy", role: .cancel) {}
                Button("Bật bộ lọc") { Task { await manager.start() } }
            } message: {
                Text("Có thể gián đoạn thông báo, Tìm, đồng bộ iCloud, đăng nhập Apple hoặc cập nhật. " +
                     (manager.policy.subdomains ? "Bạn đang chặn cả tên miền con." :
                      "Tên miền con được phép trong phạm vi lọc có thể được phân giải qua Cloudflare."))
            }
            .alert("Gỡ cấu hình QCShield?", isPresented: $confirmRemove) {
                Button("Hủy", role: .cancel) {}
                Button("Gỡ", role: .destructive) { Task { await manager.remove() } }
            }
            .alert("QCShield", isPresented: Binding(get: { manager.message != nil },
                                                    set: { if !$0 { manager.message = nil } })) {
                Button("Đóng", role: .cancel) {}
            } message: { Text(manager.message ?? "") }
        }
        .tint(accent)
    }

    private var control: some View {
        VStack(alignment: .leading, spacing: 18) {
            Label("DNS CỤC BỘ", systemImage: "network")
                .font(.caption.weight(.bold)).tracking(1.4)
                .foregroundStyle(Color(red: 0.55, green: 0.92, blue: 0.85))
            HStack(spacing: 14) {
                Image(systemName: manager.status == .connected ? "checkmark.shield.fill" : "shield")
                    .font(.largeTitle)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(manager.label).font(.title2.bold())
                    Text("\(count) tên miền đã chọn").font(.subheadline)
                }
            }
            Button {
                if manager.canStop { manager.stop() }
                else if !manager.loaded { Task { await manager.refresh() } }
                else { confirmStart = true }
            } label: {
                Label(manager.canStop ? "Tắt bộ lọc" : manager.loaded ? "Bật bộ lọc" : "Thử lại",
                      systemImage: manager.loaded ? "power" : "arrow.clockwise")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 14))
                    .foregroundStyle(Color(red: 0.03, green: 0.23, blue: 0.24))
            }
            .buttonStyle(.plain)
            .disabled(manager.busy || manager.status == .disconnecting ||
                      (manager.loaded && !manager.canStop && count == 0))
        }
        .padding(20)
        .foregroundStyle(.white)
        .background(LinearGradient(colors: [Color(red: 0.05, green: 0.14, blue: 0.23),
                                             Color(red: 0.02, green: 0.35, blue: 0.34)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func domainRow(_ name: String) -> some View {
        let parent = manager.policy.parent(of: name)
        let picked = manager.policy.selected.contains(name)
        return Button {
            if picked { manager.policy.selected.remove(name) }
            else { manager.policy.selected.insert(name) }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(name).font(.subheadline.monospaced()).foregroundStyle(.primary)
                    if let parent = parent {
                        Text("Đã bao gồm trong \(parent)").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 4)
                Image(systemName: picked || parent != nil ? "checkmark.circle.fill" : "circle")
                    .font(.title3).foregroundStyle(picked || parent != nil ? accent : Color.secondary)
                    .accessibilityHidden(true)
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(picked || parent != nil ? "Đã chọn" : "Chưa chọn")
        .disabled(!manager.editable || parent != nil)
    }
}

private struct HelpView: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section("Khi bật") {
                    Text("iOS sẽ yêu cầu quyền thêm cấu hình VPN. QCShield chỉ tạo một tuyến đến máy chủ DNS ảo trên thiết bị. Truy vấn bị chặn nhận phản hồi NXDOMAIN.")
                    Text("Bộ lọc không ghi lịch sử truy vấn. Ở chế độ chính xác, Cloudflare có thể nhận tên miền con được phép cùng địa chỉ IP của bạn.")
                }
                Section("Giới hạn") {
                    Text("Trạng thái kết nối chỉ cho biết VPN đang chạy. DNS riêng, IP trực tiếp, kết quả lưu đệm và một số dịch vụ hệ thống có thể không qua VPN.")
                }
                Section("Khôi phục kết nối") {
                    Text("Nhấn Tắt bộ lọc hoặc tắt VPN trong Cài đặt. Nếu cần, quay lại cuối danh sách để gỡ cấu hình QCShield. Mở lại ứng dụng bị ảnh hưởng.")
                }
            }
            .navigationTitle("Cách hoạt động")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Xong") { dismiss() } } }
        }
    }
}
