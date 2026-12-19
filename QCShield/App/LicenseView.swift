import SwiftUI

struct LicenseView: View {
    @ObservedObject var access: LicenseStore
    @ObservedObject var vpn: TunnelManager
    @ObservedObject var store: GroupStore
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @State private var reveal = false
    @State private var remove = false
    @State private var success = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    VStack(alignment: .leading, spacing: 14) {
                        if let suffix = access.suffix {
                            HStack {
                                Text("•••• \(suffix)").font(.body.monospaced().bold())
                                Spacer()
                                Button("Kiểm tra lại") {
                                    Task { await access.refresh(force: true) }
                                }.disabled(access.checking)
                            }
                            Divider()
                        }
                        if !access.unlocked {
                            Text("Key kích hoạt").font(.headline)
                            HStack {
                                Group {
                                    if reveal { TextField("Dán key bắt đầu bằng QC-", text: $input) }
                                    else { SecureField("Dán key bắt đầu bằng QC-", text: $input) }
                                }
                                .keyboardType(.asciiCapable).autocorrectionDisabled()
                                .textInputAutocapitalization(.characters).privacySensitive()
                                Button { reveal.toggle() } label: {
                                    Image(systemName: reveal ? "eye.slash" : "eye").frame(width: 36, height: 44)
                                }.accessibilityLabel(reveal ? "Ẩn key" : "Hiện key")
                            }
                            .padding(.horizontal, 12).padding(.vertical, 4)
                            .background(Palette.page, in: RoundedRectangle(cornerRadius: 14))
                            if !input.isEmpty && Activation.clean(input) == nil {
                                Text("Kiểm tra lại 4 cụm, mỗi cụm 8 ký tự sau QC-.").font(.footnote).foregroundStyle(.secondary)
                            }
                            Button {
                                Task {
                                    if await access.activate(input) {
                                        input = ""
                                        success = true
                                        if store.book.builtIn?.enabled == false { store.setBuiltIn(true) }
                                    }
                                }
                            } label: {
                                Label("Kích hoạt", systemImage: "key.fill")
                                    .font(.headline).frame(maxWidth: .infinity, minHeight: 36)
                            }.buttonStyle(.borderedProminent)
                                .disabled(Activation.clean(input) == nil || access.checking || vpn.runningPreset)
                        }
                        if access.checking { ProgressView("Đang xác thực…") }
                        if let issue = access.issue {
                            Label(issue, systemImage: "exclamationmark.circle").font(.subheadline).foregroundStyle(.orange)
                        }
                        if success && access.unlocked {
                            Text("Đã chọn nhóm. Trở về màn hình chính để bật bộ lọc hoặc áp dụng thay đổi.").font(.subheadline)
                        }
                        if access.suffix != nil {
                            Button("Gỡ key khỏi máy", role: .destructive) { remove = true }
                                .disabled(access.checking || vpn.canStop || vpn.busy)
                        }
                        if vpn.canStop && access.suffix != nil {
                            Text("Tắt VPN trước khi gỡ hoặc đổi key.").font(.footnote).foregroundStyle(.secondary)
                        }
                    }.padding(18).background(Palette.panel, in: RoundedRectangle(cornerRadius: 22))

                    VStack(alignment: .leading, spacing: 17) {
                        detail("iphone", "Một key cho một thiết bị", "Thời hạn tính từ lần kích hoạt đầu tiên. Khi đổi máy, nhờ quản trị viên cấp lại key.")
                        detail("clock.badge.checkmark", "Gia hạn và thu hồi", "Nhấn Kiểm tra lại sau khi được gia hạn. Nếu key hết hiệu lực, các nhóm cá nhân vẫn dùng được.")
                        detail("lock.shield", "Xác thực trực tuyến", "Máy chủ nhận key và mã ngẫu nhiên của ứng dụng khi kích hoạt. Các lần sau chỉ gửi mã phiên. Danh sách DNS không được gửi đi.")
                    }.padding(.horizontal, 5)
                    Text("Khi chạy, VPN kiểm tra key khoảng mỗi phút. Mất mạng quá 3 phút có thể khiến nhóm bị tắt sớm hơn hạn.")
                        .font(.footnote).foregroundStyle(.secondary)
                }.padding(18).frame(maxWidth: 660).frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Palette.page.ignoresSafeArea())
            .navigationTitle("Quản lý kích hoạt").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Xong") { dismiss() }.disabled(access.checking) } }
            .interactiveDismissDisabled(access.checking)
            .alert("Gỡ key khỏi máy?", isPresented: $remove) {
                Button("Hủy", role: .cancel) {}
                Button("Gỡ key", role: .destructive) { access.forget(); success = false }
            } message: { Text("Bạn cần nhập lại key để sử dụng. Gỡ key không chuyển quyền cho máy khác và không đặt lại thời hạn.") }
        }.tint(Palette.tint)
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(systemName: access.unlocked ? "checkmark.shield.fill" : "lock.shield.fill")
                .font(.system(size: 28)).foregroundStyle(Palette.mint)
                .frame(width: 58, height: 66).background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 19))
            VStack(alignment: .leading, spacing: 6) {
                Text(BlockGroup.builtInName).font(.title3.bold())
                Text(access.unlocked ? access.label : "Chưa kích hoạt").font(.subheadline).foregroundStyle(Palette.mint)
            }
            Spacer(minLength: 0)
        }.padding(20).foregroundStyle(.white)
        .background(LinearGradient(colors: [Palette.ink, Palette.deep], startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 24))
    }

    private func detail(_ icon: String, _ title: String, _ description: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon).font(.title3).foregroundStyle(Palette.tint).frame(width: 24)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.bold())
                Text(description).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
