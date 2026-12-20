import SwiftUI
import NetworkExtension

struct ToolsView: View {
    let openLicense: () -> Void
    @ObservedObject var access: LicenseStore
    private var allowed: RuleBook { store.book.permitted(access.unlocked) }
    @ObservedObject var vpn: TunnelManager
    @ObservedObject var store: GroupStore
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @State private var remove = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Kích hoạt") {
                    Button(action: openLicense) {
                        Label(BlockGroup.builtInName, systemImage: "key.fill")
                    }
                }
                Section("Nhóm cá nhân") {
                    NavigationLink {
                        BackupView(store: store)
                    } label: {
                        Label("Sao lưu và khôi phục", systemImage: "externaldrive.fill")
                    }
                }
                Section {
                    TextField("Nhập tên miền hoặc URL", text: $input)
                        .autocorrectionDisabled().textInputAutocapitalization(.never).keyboardType(.URL)
                    if !input.isEmpty { lookup }
                } header: { Text("Tra cứu quy tắc") }
                footer: { Text("Đối chiếu với các nhóm đang chọn trên máy. Không gửi truy vấn mạng.") }

                Section {
                    Label(vpn.label, systemImage: "network")
                    if vpn.hasChanges(FilterSelection(allowed)) {
                        Text("Có thay đổi chưa áp dụng. Quay lại màn hình chính để cập nhật VPN.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    if vpn.status == .connected && !vpn.needsRestart {
                        LabeledContent("Đã chặn trong phiên", value: vpn.counterText)
                        if let counts = vpn.counts {
                            LabeledContent("Quảng cáo", value: counts.ads.formatted())
                            LabeledContent("Theo dõi", value: counts.tracking.formatted())
                            LabeledContent("Khác", value: (counts.blocked - counts.ads - counts.tracking).formatted())
                            LabeledContent("Lỗi gửi phản hồi", value: counts.writeErrors.formatted())
                        }
                        if let time = vpn.readings.updated {
                            LabeledContent("Cập nhật gần nhất", value: time.formatted(date: .omitted, time: .standard))
                        }
                        Button { vpn.refreshCounter() } label: {
                            Label("Đọc lại bộ đếm", systemImage: "arrow.clockwise")
                        }.disabled(vpn.testing || vpn.busy)
                        Button { vpn.checkDNS() } label: {
                            Label(vpn.testing ? "Đang kiểm tra…" : "Kiểm tra DNS", systemImage: "waveform.path.ecg")
                        }.disabled(vpn.testing || vpn.onlyWaiting)
                        if let result = vpn.testResult { Text(result).font(.subheadline) }
                    }
                } header: { Text("VPN và DNS") }
                footer: {
                    Text("Bộ đếm tính phản hồi DNS đã chặn thành công trong phiên này. Truy vấn thử không cộng vào tổng. Kiểm tra DNS dùng tên miền con ngẫu nhiên trong cấu hình VPN hiện tại. Nếu thiết bị dùng DNS khác, máy chủ đó có thể nhận truy vấn thử.")
                }

                if vpn.installed {
                    Section("Quản lý") {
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
            .alert("Gỡ cấu hình VPN QCShield?", isPresented: $remove) {
                Button("Hủy", role: .cancel) {}
                Button("Gỡ", role: .destructive) { dismiss(); Task { await vpn.remove() } }
            } message: { Text("Danh sách nhóm và tên miền vẫn được lưu trên máy.") }
        }
    }

    @ViewBuilder private var lookup: some View {
        if let host = Hostname.normalize(input) {
            if allowed.coverageLabel(for: host) != nil {
                Label("Khớp nhóm đang chọn", systemImage: "checkmark.shield.fill")
                    .foregroundStyle(Palette.tint)
                if let filter = allowed.privacy.match(host) {
                    Label(filter.title, systemImage: filter.icon).font(.subheadline)
                }
                ForEach(allowed.groups.filter { g in
                    g.enabled && g.selected.contains { host == $0 || host.hasSuffix("." + $0) }
                }) { group in Label(group.name, systemImage: group.symbol).font(.subheadline) }
            } else {
                Label("Không khớp quy tắc đã chọn", systemImage: "minus.circle")
            }
        } else { Text("Tên miền chưa hợp lệ.").foregroundStyle(.secondary) }
    }
}
