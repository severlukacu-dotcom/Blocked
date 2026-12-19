import SwiftUI
import NetworkExtension

struct ToolsView: View {
    @ObservedObject var vpn: TunnelManager
    @ObservedObject var store: GroupStore
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @State private var remove = false
    @State private var restore = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Nhập tên miền hoặc URL", text: $input)
                        .autocorrectionDisabled().textInputAutocapitalization(.never).keyboardType(.URL)
                    if !input.isEmpty { lookup }
                } header: { Text("Tra cứu quy tắc") }
                footer: { Text("Đối chiếu với các nhóm đang chọn trên máy. Không gửi truy vấn mạng.") }

                Section {
                    Label(vpn.label, systemImage: "network")
                    if vpn.hasChanges(store.book.active) {
                        Text("Có thay đổi chưa áp dụng. Quay lại màn hình chính để cập nhật VPN.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    if vpn.status == .connected && !vpn.needsRestart {
                        if let counts = vpn.counts {
                            LabeledContent("Đã chặn trong phiên", value: counts.blocked.formatted())
                            LabeledContent("Lỗi gửi phản hồi", value: counts.writeErrors.formatted())
                        }
                        Button { vpn.checkDNS() } label: {
                            Label(vpn.testing ? "Đang kiểm tra…" : "Kiểm tra DNS", systemImage: "waveform.path.ecg")
                        }.disabled(vpn.testing)
                        if let result = vpn.testResult { Text(result).font(.subheadline) }
                    }
                } header: { Text("VPN và DNS") }
                footer: {
                    Text("Kiểm tra DNS dùng tên miền con ngẫu nhiên trong cấu hình VPN hiện tại. Nếu thiết bị dùng DNS khác, máy chủ đó có thể nhận truy vấn thử.")
                }

                Section("Quản lý") {
                    Button { restore = true } label: {
                        Label("Thêm lại nhóm mặc định", systemImage: "arrow.counterclockwise")
                    }
                    if vpn.installed {
                        Button(role: .destructive) { remove = true } label: {
                            Label("Gỡ cấu hình VPN", systemImage: "trash")
                        }.disabled(!vpn.editable)
                    }
                }
                Section("Quyền riêng tư") {
                    Text("Danh sách được lưu trên máy. Chỉ tên miền đã chọn được đưa vào cấu hình VPN. QCShield không lưu lịch sử truy vấn.")
                    Text("Bộ lọc DNS không ngắt kết nối cũ và không tắt tính năng Tìm. DNS riêng, bộ nhớ đệm và địa chỉ IP trực tiếp có thể nằm ngoài phạm vi lọc.")
                    Text("Tắt bộ lọc trên màn hình chính hoặc tắt VPN trong Cài đặt để ngừng chặn. Sau đó bạn có thể gỡ cấu hình VPN tại đây.")
                    LabeledContent("QCShield", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
                }
                if let error = store.failure { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("Công cụ").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Xong") { dismiss() } } }
            .alert("Thêm nhóm mặc định?", isPresented: $restore) {
                Button("Hủy", role: .cancel) {}
                Button("Thêm") { store.restoreDefaults(); dismiss() }
            } message: { Text("Thêm một nhóm đang tắt với 11 tên miền gốc. Các nhóm hiện tại được giữ nguyên.") }
            .alert("Gỡ cấu hình VPN QCShield?", isPresented: $remove) {
                Button("Hủy", role: .cancel) {}
                Button("Gỡ", role: .destructive) { dismiss(); Task { await vpn.remove() } }
            } message: { Text("Danh sách nhóm và tên miền vẫn được lưu trên máy.") }
        }
    }

    @ViewBuilder private var lookup: some View {
        if let host = Hostname.normalize(input) {
            if let source = store.book.coveringRule(for: host) {
                Label("Khớp quy tắc \(source)", systemImage: "checkmark.shield.fill")
                    .foregroundStyle(Palette.tint)
                ForEach(store.book.groups.filter { g in
                    g.enabled && g.selected.contains { host == $0 || host.hasSuffix("." + $0) }
                }) { group in Label(group.name, systemImage: group.symbol).font(.subheadline) }
            } else {
                Label("Không khớp quy tắc đã chọn", systemImage: "minus.circle")
            }
        } else { Text("Tên miền chưa hợp lệ.").foregroundStyle(.secondary) }
    }
}
