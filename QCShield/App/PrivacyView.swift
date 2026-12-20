import SwiftUI
import NetworkExtension

extension GroupStore {
    func filterSwitch(_ kind: PrivacyFilter) -> Binding<Bool> {
        Binding(get: { self.book.privacy.enabled.contains(kind) }, set: { value in
            self.change { $0.privacy.set(kind, enabled: value) }
        })
    }
}

struct PrivacyCard: View {
    @ObservedObject var store: GroupStore
    @ObservedObject var vpn: TunnelManager
    let open: (PrivacyFilter) -> Void

    private func summary(_ kind: PrivacyFilter) -> String {
        let count = store.book.privacy.selected(kind).count
        let scope = "\(count) tên miền"
        guard vpn.status == .connected, let stats = vpn.counts else { return scope }
        let blocked = kind == .ads ? stats.ads : stats.tracking
        return "\(scope) · Đã chặn \(blocked.formatted())"
    }

    var body: some View {
        VStack(spacing: 12) {
            ForEach(PrivacyFilter.allCases) { kind in
                if kind != .ads { Divider() }
                HStack(spacing: 10) {
                    Button { open(kind) } label: {
                        HStack(spacing: 12) {
                            let color = kind == .ads ? Palette.tint : Color.indigo
                            Image(systemName: kind.icon).font(.title3.bold()).foregroundStyle(color)
                                .frame(width: 46, height: 46)
                                .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 15))
                            VStack(alignment: .leading, spacing: 4) {
                                Text(kind.title).font(.headline)
                                Text(summary(kind)).font(.caption).foregroundStyle(.secondary)
                            }.multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityHint("Xem tên miền và chỉnh ngoại lệ")
                    Toggle(kind.title, isOn: store.filterSwitch(kind))
                        .labelsHidden().tint(Palette.tint).accessibilityIdentifier(kind.rawValue + "Switch")
                }
            }
        }
        .padding(15).background(Palette.panel, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

struct PrivacyView: View {
    @ObservedObject var store: GroupStore
    @ObservedObject var vpn: TunnelManager
    @Environment(\.dismiss) private var dismiss
    @State private var kind: PrivacyFilter
    @State private var search = ""
    @State private var exceptionsOnly = false
    @State private var confirmingRestore = false

    init(kind: PrivacyFilter, store: GroupStore, vpn: TunnelManager) {
        self.store = store
        self.vpn = vpn
        _kind = State(initialValue: kind)
    }

    private var settings: FilterPreferences { store.book.privacy }
    private var selected: Int { settings.selected(kind).count }
    private var omitted: Int { kind.hosts.count - selected }
    private var matches: [String] {
        let needle = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let host = Hostname.normalize(needle)
        return kind.hosts.filter { zone in
            (!exceptionsOnly || settings.excluded.contains(zone)) &&
            (needle.isEmpty || zone.contains(needle) || host == zone || host?.hasSuffix("." + zone) == true)
        }
    }
    private var help: String {
        if vpn.hasPendingPrivacy(settings) {
            return settings.active.isEmpty
                ? "Nhấn Xong để cập nhật hoặc tắt bộ lọc VPN ở màn hình chính."
                : "Nhấn Xong rồi chọn Áp dụng thay đổi để cập nhật VPN."
        }
        if !settings.enabled.contains(kind) {
            return "Danh sách đã lưu. Bật công tắc để chọn bộ lọc này."
        }
        if !vpn.canStop { return "Nhấn Xong rồi bật nút nguồn ở màn hình chính để lọc DNS." }
        return "Đã chọn trong cấu hình VPN hiện tại."
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Bộ lọc", selection: $kind) {
                        ForEach(PrivacyFilter.allCases) { item in Text(item.shortName).tag(item) }
                    }.pickerStyle(.segmented)
                        .onChange(of: kind) { _ in search = ""; exceptionsOnly = false }
                    overview
                }.listRowInsets(EdgeInsets(top: 5, leading: 0, bottom: 5, trailing: 0))
                    .listRowBackground(Color.clear).listRowSeparator(.hidden)
                Section {
                    HStack(spacing: 9) {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("Tìm tên miền hoặc dán URL", text: $search)
                            .textInputAutocapitalization(.never).keyboardType(.URL).autocorrectionDisabled()
                        if !search.isEmpty {
                            Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }
                                .buttonStyle(.plain).accessibilityLabel("Xóa tìm kiếm")
                        }
                    }
                    Toggle("Chỉ xem ngoại lệ (\(omitted))", isOn: $exceptionsOnly)
                    if omitted > 0 {
                        Button("Khôi phục \(omitted) quy tắc đã bỏ qua") { confirmingRestore = true }
                    }
                } footer: {
                    Text("Bỏ chọn để loại tên miền và các miền con khỏi bộ lọc này. Quy tắc trong nhóm cá nhân vẫn có hiệu lực.")
                }
                if let failure = store.failure { Text(failure).foregroundStyle(.red) }
                rules
            }
            .navigationTitle("Tùy chỉnh bộ lọc").navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Xong") { dismiss() } } }
            .alert("Khôi phục toàn bộ danh sách?", isPresented: $confirmingRestore) {
                Button("Hủy", role: .cancel) {}
                Button("Khôi phục") {
                    if store.change({ $0.privacy.restore(kind) }) { exceptionsOnly = false }
                }
            } message: {
                Text("Tất cả ngoại lệ của bộ lọc \(kind.shortName) sẽ bị xóa. Công tắc chính được giữ nguyên.")
            }
        }.tint(Palette.tint)
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: store.filterSwitch(kind)) {
                Label(kind.title, systemImage: kind.icon).font(.headline)
            }.tint(Palette.mint)
            HStack(alignment: .firstTextBaseline) {
                Text("\(selected)/\(kind.hosts.count)").font(.system(.title, design: .rounded, weight: .bold))
                    .foregroundStyle(Palette.mint).monospacedDigit()
                Text("tên miền đã chọn").font(.subheadline)
            }
            ProgressView(value: Double(selected), total: Double(kind.hosts.count)).tint(Palette.mint)
            Text(help).font(.footnote).foregroundStyle(.white.opacity(0.9)).fixedSize(horizontal: false, vertical: true)
        }
        .padding(18).foregroundStyle(.white)
        .background(LinearGradient(colors: [Palette.ink, Palette.deep], startPoint: .topLeading,
                                   endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 22))
    }

    private var rules: some View {
        let visible = matches
        let prefs = settings
        let personal = RuleBook(groups: store.book.personal)
        let lastRule = selected == 1
        return Section {
            if visible.isEmpty {
                Text(search.isEmpty && exceptionsOnly ? "Chưa có ngoại lệ." : "Không tìm thấy quy tắc phù hợp.")
                    .foregroundStyle(.secondary)
            }
            ForEach(visible, id: \.self) { zone in
                let included = !prefs.excluded.contains(zone)
                Button {
                    store.change { $0.privacy.set(zone, in: kind, blocked: !included) }
                } label: {
                    HStack {
                        Image(systemName: included ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(included ? Palette.tint : Color.secondary)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: zone).font(.subheadline).foregroundStyle(.primary)
                            if !included && personal.coverageLabel(for: zone) != nil {
                                Text("Vẫn khớp nhóm cá nhân").font(.caption).foregroundStyle(.orange)
                            }
                        }
                        Spacer()
                    }.frame(minHeight: 38).contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .disabled(lastRule && included)
                    .accessibilityValue(included ? "Đã chọn" : "Đã bỏ qua")
            }
        } header: {
            Text(lastRule ? "Tắt bộ lọc nếu muốn bỏ quy tắc cuối" : "Tên miền · \(visible.count)")
        } footer: {
            Text("Lọc DNS chỉ phân biệt được tên miền. Quảng cáo dùng chung tên miền với nội dung có thể vẫn xuất hiện.")
        }
    }
}
