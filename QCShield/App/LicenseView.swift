import SwiftUI
import UIKit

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
                    devicePanel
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
                        if access.needsRegistration && access.unlocked {
                            Text("Key 1.7 vẫn giữ nguyên thời hạn. Nhấn cập nhật để đăng ký thông tin máy này.")
                                .font(.subheadline)
                            Button("Cập nhật thiết bị") {
                                Task { _ = await access.activate() }
                            }.disabled(access.checking || vpn.canStop)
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
                        if access.checking && !access.unlocked { ProgressView("Đang xác thực…") }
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
                        detail("iphone", "Mỗi máy có thời hạn riêng", "Mỗi UID mới nhận đủ thời lượng từ lần kích hoạt đầu trên máy đó. Key nhiều máy hỗ trợ tối đa 10.000 thiết bị.")
                        detail("clock.arrow.circlepath", "Cài lại trên cùng máy", "Đồng hồ vẫn chạy khi gỡ app. Nhập lại key cũ với cùng UID để dùng thời gian còn lại. Nếu UID thay đổi, hãy liên hệ quản trị viên.")
                        detail("clock.badge.checkmark", "Gia hạn và thu hồi", "Nhấn Kiểm tra lại sau khi được gia hạn. Nếu key hết hiệu lực, các nhóm cá nhân vẫn dùng được.")
                        detail("lock.shield", "Xác thực trực tuyến", "Chỉ gửi mã phiên khi kiểm tra. Danh sách DNS và tên cá nhân của iPhone không được gửi đi.")
                    }.padding(.horizontal, 5)
                    Text("Khi chạy, VPN kiểm tra key khoảng mỗi phút. Nếu quá 3 phút chưa xác thực lại được, nhóm cần key tạm dừng và tự thử lại. Khi key hết hạn, VPN vẫn bật nhưng tiếp tục lọc các quy tắc không cần key đã áp dụng.")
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

    private var devicePanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: "iphone").font(.title).foregroundStyle(Palette.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(access.model).font(.headline)
                    Text(access.os).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                if let limit = access.grant?.deviceLimit {
                    Text(limit == 1 ? "1 máy" : "Tối đa \(limit) máy")
                        .font(.caption.bold()).foregroundStyle(Palette.tint)
                        .padding(8).background(Palette.tint.opacity(0.1), in: Capsule())
                }
            }
            Divider()
            HStack {
                Text("UID").font(.caption.bold()).foregroundStyle(.secondary)
                Text(access.uid.isEmpty ? "Chưa có" : access.uid).font(.caption.monospaced())
                    .lineLimit(1).minimumScaleFactor(0.75).textSelection(.enabled).privacySensitive()
                Spacer(minLength: 0)
                if !access.uid.isEmpty {
                    Button {
                        UIPasteboard.general.string = access.uid
                    } label: {
                        Image(systemName: "doc.on.doc").frame(width: 34, height: 34)
                    }.accessibilityLabel("Sao chép UID QCShield")
                }
            }
            Text("Quản trị viên thấy mẫu máy, phiên bản hệ điều hành, UID QCShield, lịch sử kích hoạt và lần xác thực gần nhất của máy này.")
                .font(.footnote).foregroundStyle(.secondary)
        }.padding(16).background(Palette.panel, in: RoundedRectangle(cornerRadius: 21))
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(systemName: access.unlocked ? "checkmark.shield.fill" : "lock.shield.fill")
                .font(.system(size: 28)).foregroundStyle(Palette.mint)
                .frame(width: 58, height: 66).background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 19))
            VStack(alignment: .leading, spacing: 6) {
                Text(BlockGroup.builtInName).font(.title3.bold())
                Text("Thời hạn trên máy này").font(.caption).foregroundStyle(.white.opacity(0.85))
                if access.unlocked {
                    KeyCountdown(access: access).font(.headline).foregroundStyle(Palette.mint)
                    if let start = access.grant?.registeredAt {
                        Text("Kích hoạt " + start.formatted(date: .numeric, time: .shortened))
                            .font(.footnote).foregroundStyle(.white.opacity(0.85))
                    }
                    Text(access.label).font(.footnote).foregroundStyle(.white.opacity(0.85))
                } else {
                    Text(access.suffix == nil ? "Chưa kích hoạt" : access.label).font(.subheadline).foregroundStyle(Palette.mint)
                }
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

struct KeyCountdown: View {
    @ObservedObject var access: LicenseStore
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let seconds = access.remaining
            Text((seconds > 0 ? "Còn " : "") + KeyClock.format(seconds)).monospacedDigit()
        }
    }
}
