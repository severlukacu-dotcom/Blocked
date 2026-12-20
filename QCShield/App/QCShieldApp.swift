import SwiftUI
import NetworkExtension
import Combine

@main
struct QCShieldApp: App {
    var body: some Scene {
        WindowGroup { Dashboard() }
    }
}

enum Palette {
    static let ink = Color(red: 0.045, green: 0.112, blue: 0.178)
    static let deep = Color(red: 0.025, green: 0.275, blue: 0.31)
    static let mint = Color(red: 0.44, green: 0.95, blue: 0.78)
    static let tint = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.26, green: 0.82, blue: 0.70, alpha: 1)
            : UIColor(red: 0.01, green: 0.43, blue: 0.40, alpha: 1)
    })
    static let panel = Color(uiColor: .secondarySystemGroupedBackground)
    static let page = Color(uiColor: .systemGroupedBackground)
}

enum Editor: Identifiable {
    case group(BlockGroup?)
    case domains(BlockGroup?, DomainRule?)
    case batch(BlockGroup)
    case backup
    case license
    case tools
    case modules
    var id: String {
        switch self {
        case .group(let g): return "g" + (g?.id.uuidString ?? "new")
        case .domains(let g, let d): return "d" + (g?.id.uuidString ?? "new") + (d?.id.uuidString ?? "add")
        case .batch(let g): return "batch" + g.id.uuidString
        case .backup: return "backup"
        case .license: return "license"
        case .tools: return "tools"
        case .modules: return "modules"
        }
    }
}

struct Dashboard: View {
    @StateObject private var access = LicenseStore()
    @State private var activeOnly = false
    @StateObject private var vpn = TunnelManager()
    @StateObject private var store = GroupStore()
    @Environment(\.scenePhase) private var phase
    @State private var sheet: Editor?
    @State private var search = ""
    @State private var folded = Set<UUID>()
    @State private var confirmation: FilterSelection?
    @State private var deleting: BlockGroup?
    @State private var removing: (UUID, DomainRule)?
    @State private var showRemove = false

    private var allowed: RuleBook { store.book.permitted(access.unlocked) }
    private var chosen: FilterSelection { FilterSelection(allowed) }
    private var query: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var filtered: [BlockGroup] {
        allowed.personal.filter { $0.matches(query) && (!activeOnly || ($0.enabled && !$0.selected.isEmpty)) }
    }

    var body: some View {
        NavigationStack {
            content
                .navigationBarHidden(true)
                .sheet(item: $sheet) { editor in
                    switch editor {
                    case .group(let group): GroupEditor(store: store, group: group)
                    case .domains(let group, let rule): DomainEditor(store: store, group: group, rule: rule)
                    case .batch(let group): BatchEditor(store: store, source: group)
                    case .backup:
                        NavigationStack {
                            BackupView(store: store)
                                .toolbar {
                                    ToolbarItem(placement: .confirmationAction) { Button("Xong") { sheet = nil } }
                                }
                        }
                    case .license: LicenseView(access: access, vpn: vpn, store: store)
                    case .modules: ModuleView()
                    case .tools: ToolsView(openLicense: { sheet = .license }, access: access, vpn: vpn, store: store)
                    }
                }
                .alert(vpn.canStop ? "Áp dụng thay đổi?" : "Bật bộ lọc DNS?", isPresented: Binding(
                    get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }
                ), presenting: confirmation) { snapshot in
                    Button("Hủy", role: .cancel) { }
                    Button(vpn.canStop ? "Kết nối lại" : "Bật bộ lọc") {
                        guard snapshot == chosen else { vpn.message = "Danh sách hoặc key đã thay đổi. Vui lòng kiểm tra lại."; return }
                        Task { await vpn.start(selection: snapshot, token: access.token) }
                    }
                } message: { snapshot in
                    Text("\(snapshot.domains.count) tên miền cùng các miền con sẽ bị chặn. " +
                         (vpn.canStop ? "VPN sẽ ngắt trong lúc áp dụng. " : "") +
                         "Lọc dịch vụ Apple có thể ảnh hưởng đến Tìm, thông báo, iCloud và đăng nhập.")
                }
                .alert("Xóa nhóm?", isPresented: Binding(get: { deleting != nil },
                         set: { if !$0 { deleting = nil } }), presenting: deleting) { group in
                    Button("Hủy", role: .cancel) {}
                    Button("Xóa nhóm", role: .destructive) {
                        store.change(notice: "Đã xóa nhóm") { $0.removePersonal(group.id) }
                    }
                } message: { group in
                    Text("Nhóm “\(group.name)” và \(group.entries.count) tên miền trong nhóm sẽ bị xóa khỏi thiết bị.")
                }
                .alert("Xóa tên miền?", isPresented: $showRemove, presenting: removing) { pair in
                    Button("Hủy", role: .cancel) {}
                    Button("Xóa", role: .destructive) {
                        store.update(pair.0, notice: "Đã xóa tên miền") { $0.entries.removeAll { $0.id == pair.1.id } }
                    }
                } message: { pair in Text(pair.1.host) }
                .alert("QCShield", isPresented: Binding(
                    get: { sheet == nil && (vpn.message != nil || store.failure != nil) },
                    set: { if !$0 { vpn.message = nil; store.failure = nil } }
                )) {
                    if !vpn.loaded { Button("Thử lại") { Task { await vpn.refresh() } } }
                    Button("Đóng", role: .cancel) {}
                } message: { Text(store.failure ?? vpn.message ?? "") }
        }
        .tint(Palette.tint)
        .task {
            async let loadVPN: Void = vpn.refresh()
            await access.refresh(force: true)
            await loadVPN
            #if targetEnvironment(simulator)
            let args = ProcessInfo.processInfo.arguments
            if args.contains("-CheckKeychain") { access.verifySimulatorStorage() }
            if args.contains("-PreviewBatch"), let group = store.book.personal.first { sheet = .batch(group) }
            if args.contains("-PreviewBackup") { sheet = .backup }
            if args.contains("-PreviewKey") { sheet = .license }
            if args.contains("-PreviewTools") { sheet = .tools }
            if args.contains("-PreviewModules") { sheet = .modules }
            #endif
        }
        .onChange(of: phase) { state in
            if state == .active {
                Task { await vpn.refresh() }
                Task { await access.refresh() }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NEVPNStatusDidChange)) { _ in
            vpn.updateStatus()
        }
        .onReceive(Timer.publish(every: 3, on: .main, in: .common).autoconnect()) { _ in
            if phase == .active { vpn.updateCounts(); Task { await access.refresh() } }
        }
    }

    private var content: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.shield.fill").font(.title2)
                        .foregroundStyle(Palette.tint)
                    Text("QCShield").font(.system(.title2, design: .rounded, weight: .bold))
                    Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "2.0").font(.caption2.bold()).foregroundStyle(Palette.tint)
                        .padding(.horizontal, 8).padding(.vertical, 4).background(Palette.tint.opacity(0.12), in: Capsule())
                    Spacer()
                    if store.canUndo {
                        Button { undo() } label: {
                            Image(systemName: "arrow.uturn.backward").font(.headline)
                                .frame(width: 44, height: 44).background(Palette.panel, in: Circle())
                        }.accessibilityLabel("Hoàn tác thay đổi nhóm cá nhân")
                    }
                    Button { sheet = .tools } label: {
                        Image(systemName: "slider.horizontal.3").font(.headline)
                            .frame(width: 44, height: 44).background(Palette.panel, in: Circle())
                    }.accessibilityLabel("Công cụ và cài đặt")
                }
                StatusPanel(vpn: vpn, selected: chosen.domains.count, groupCount: allowed.activeGroupCount) {
                    confirmation = chosen
                }
                if let preset = allowed.builtIn {
                    BuiltInCard(group: preset, access: access, setEnabled: store.setBuiltIn) { sheet = .license }
                }
                HStack(spacing: 10) {
                    action("Thêm tên miền", "plus.circle.fill") {
                        activeOnly = false
                        sheet = .domains(store.book.addTarget, nil)
                    }
                    action("Tạo nhóm", "folder.badge.plus") { activeOnly = false; sheet = .group(nil) }
                    action("Sao lưu", "externaldrive.fill") { sheet = .backup }
                }
                Button { sheet = .modules } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "square.stack.3d.up.fill").font(.title3)
                            .foregroundStyle(Palette.tint).frame(width: 40, height: 40)
                            .background(Palette.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Module").font(.headline)
                            Text("Nhập tệp và mô phỏng trên máy").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.subheadline.bold()).foregroundStyle(.secondary)
                    }
                    .padding(14).background(Palette.panel, in: RoundedRectangle(cornerRadius: 19))
                }.buttonStyle(.plain)
                HStack {
                    Text("Nhóm cá nhân").font(.system(.title3, design: .rounded, weight: .bold))
                    Text("\(filtered.count)").font(.caption.bold()).foregroundStyle(Palette.tint)
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(Palette.tint.opacity(0.12), in: Capsule())
                    Spacer()
                    if !store.book.personal.isEmpty && query.isEmpty {
                        Button(folded.isEmpty ? "Thu gọn" : "Mở tất cả") {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                folded = folded.isEmpty ? Set(store.book.personal.map(\.id)) : []
                            }
                        }.font(.subheadline)
                    }
                }.padding(.top, 6)
                if !store.book.personal.isEmpty || !query.isEmpty || activeOnly {
                    HStack(spacing: 9) {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("Tìm nhóm hoặc tên miền", text: $search)
                            .autocorrectionDisabled().textInputAutocapitalization(.never)
                        if !search.isEmpty {
                            Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }
                                .accessibilityLabel("Xóa tìm kiếm")
                        }
                        Button { activeOnly.toggle() } label: {
                            Image(systemName: activeOnly ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                                .font(.title3).frame(width: 32, height: 44)
                        }.accessibilityLabel(activeOnly ? "Hiện mọi nhóm" : "Chỉ hiện nhóm đang chọn")
                    }
                    .padding(.horizontal, 14).frame(minHeight: 46)
                    .background(Palette.panel, in: RoundedRectangle(cornerRadius: 15))
                }
                if activeOnly {
                    Button { activeOnly = false } label: {
                        Label("Đang chọn", systemImage: "xmark.circle.fill").font(.footnote.bold())
                            .padding(9).background(Palette.tint.opacity(0.12), in: Capsule())
                    }
                }
                if filtered.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "folder.badge.plus").font(.title).foregroundStyle(Palette.tint)
                        Text(store.book.personal.isEmpty ? "Danh sách riêng của bạn" : "Không có kết quả").font(.headline)
                        if store.book.personal.isEmpty {
                            Text("Tạo nhóm để chặn các tên miền riêng mà không cần key.")
                                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                            Button("Tạo nhóm đầu tiên") { activeOnly = false; sheet = .group(nil) }
                        } else { Button("Xóa bộ lọc") { search = ""; activeOnly = false } }
                    }
                    .frame(maxWidth: .infinity).padding(20)
                    .background(Palette.panel, in: RoundedRectangle(cornerRadius: 20))
                }
                ForEach(filtered) { group in
                    GroupCard(unlocked: access.unlocked, store: store, group: group, query: query,
                              expanded: !query.isEmpty || !folded.contains(group.id),
                              fold: {
                        if !query.isEmpty { search = ""; folded.insert(group.id); return }
                        withAnimation(.easeInOut(duration: 0.2)) {
                            if !folded.insert(group.id).inserted { folded.remove(group.id) }
                        }
                    }, edit: { sheet = $0 }, deleteGroup: { deleting = group },
                       deleteRule: { removing = (group.id, $0); showRemove = true })
                }
                if !store.book.personal.isEmpty {
                    Text("Mỗi quy tắc bao gồm cả miền con. Dùng nút … để quản lý nhóm.")
                        .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4)
                }
            }
            .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 28)
            .frame(maxWidth: 680).frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await vpn.refresh(); await access.refresh(force: true) }
        .background(Palette.page.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) { feedback }
        .safeAreaInset(edge: .bottom) {
            if vpn.status == .connected && vpn.hasChanges(chosen) && !vpn.busy {
                Button {
                    if chosen.domains.isEmpty { vpn.stop() } else { confirmation = chosen }
                } label: {
                    Label(chosen.domains.isEmpty ? "Không còn quy tắc · Tắt VPN" : "Áp dụng thay đổi",
                          systemImage: "arrow.triangle.2.circlepath")
                        .font(.headline).foregroundStyle(Palette.ink)
                        .frame(maxWidth: 580, minHeight: 52)
                        .background(Palette.mint, in: RoundedRectangle(cornerRadius: 16))
                }
                .padding(.horizontal, 18).padding(.vertical, 10)
                .frame(maxWidth: .infinity).background(.regularMaterial)
            }
        }
    }

    private func undo() {
        store.undo()
        if store.failure == nil { search = ""; folded.removeAll() }
    }

    @ViewBuilder private var feedback: some View {
        if let notice = store.notice {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.tint)
                Text(notice).font(.subheadline)
                Spacer(minLength: 0)
                if store.canUndo {
                    Button(notice == "Đã hoàn tác" ? "Hoàn tác tiếp" : "Hoàn tác") { undo() }
                        .font(.subheadline.bold()).frame(minHeight: 44)
                }
                Button { store.notice = nil } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        .frame(width: 32, height: 44)
                }.accessibilityLabel("Đóng thông báo")
            }
            .padding(.horizontal, 16).padding(.vertical, 4)
            .background(.regularMaterial)
        }
    }

    private func action(_ title: String, _ symbol: String, _ perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            VStack(spacing: 8) {
                Image(systemName: symbol).font(.title3)
                Text(title).font(.caption.weight(.semibold)).foregroundStyle(.primary)
                    .lineLimit(1).minimumScaleFactor(0.75)
            }
            .padding(.horizontal, 3).frame(maxWidth: .infinity, minHeight: 74)
            .background(Palette.panel, in: RoundedRectangle(cornerRadius: 19))
        }
    }
}

private struct StatusPanel: View {
    @ObservedObject var vpn: TunnelManager
    let selected: Int
    let groupCount: Int
    let start: () -> Void
    private var live: Bool { vpn.status == .connected }
    private var title: String {
        if vpn.busy { return "Đang cập nhật" }
        if !vpn.loaded { return "Chưa kết nối" }
        switch vpn.status {
        case .connected: return vpn.onlyWaiting ? "VPN bật · Tạm dừng lọc" : "VPN đã bật"
        case .connecting, .reasserting: return "Đang kết nối"
        case .disconnecting: return "Đang tắt"
        default: return "Bộ lọc đang tắt"
        }
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false
    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        Image(systemName: "network")
                        Text("DNS CỤC BỘ").tracking(1.2)
                    }.font(.caption.bold()).foregroundStyle(Palette.mint)
                    Text(title).font(.system(.title2, design: .rounded, weight: .bold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(live ? "Chạm để ngắt kết nối" : selected > 0 ? "Chạm nút nguồn để bật" : "Chọn nhóm để bắt đầu")
                        .font(.caption).foregroundStyle(.white.opacity(0.82))
                }
                Spacer(minLength: 0)
                power
            }.padding(.horizontal, 6).padding(.top, 5)
            HStack(spacing: 6) {
                metric("\(groupCount)", "Nhóm chọn")
                Divider().frame(height: 25).overlay(.white.opacity(0.14))
                metric("\(selected)", "Tên miền")
                Divider().frame(height: 25).overlay(.white.opacity(0.14))
                metric(vpn.counterText, "Đã chặn")
            }.padding(.vertical, 12).background(.black.opacity(0.18), in: RoundedRectangle(cornerRadius: 19))
            if live && (vpn.counts == nil || vpn.needsRestart || vpn.pausedPreset || vpn.counterStale || (vpn.counts?.writeErrors ?? 0) > 0) {
                Text(vpn.label).font(.footnote).fixedSize(horizontal: false, vertical: true)
                if vpn.counterStale && !vpn.testing {
                    Button { vpn.refreshCounter() } label: {
                        Label("Đọc lại bộ đếm", systemImage: "arrow.clockwise")
                            .font(.subheadline.weight(.semibold)).frame(minHeight: 38)
                    }.tint(Palette.mint)
                }
            }
        }
        .foregroundStyle(.white).padding(15)
        .background {
            ZStack {
                LinearGradient(colors: [Palette.ink, Color(red: 0.03, green: 0.24, blue: 0.32), Palette.deep],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Canvas { context, size in
                    for row in 0..<14 {
                        let y = CGFloat(row) * 6
                        var path = Path()
                        path.move(to: CGPoint(x: size.width * 0.26, y: size.height + y))
                        path.addCurve(to: CGPoint(x: size.width + 12, y: y - 54),
                            control1: CGPoint(x: size.width * 0.70, y: size.height * 0.48 + y),
                            control2: CGPoint(x: size.width * 0.77, y: size.height * 0.86 - y))
                        context.stroke(path, with: .color(Palette.mint.opacity(0.13)), lineWidth: 0.9)
                    }
                }.accessibilityHidden(true)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 29, style: .continuous))
        .shadow(color: Palette.ink.opacity(0.14), radius: 12, y: 6)
    }

    private var power: some View {
        Button {
            if vpn.canStop { vpn.stop() }
            else if !vpn.loaded { Task { await vpn.refresh() } }
            else { start() }
        } label: {
            ZStack {
                Circle().fill(Palette.mint.opacity(live ? 0.18 : 0.08))
                Circle().stroke(Palette.mint.opacity(0.42), lineWidth: 1)
                    .scaleEffect(pulse && live && !reduceMotion ? 1.08 : 0.95)
                Circle().stroke(Palette.mint.opacity(0.48), lineWidth: 2).padding(8)
                Circle().fill(live ? Palette.mint : Color.white).padding(14)
                    .shadow(color: Palette.mint.opacity(live ? 0.5 : 0.1), radius: 12)
                Image(systemName: vpn.loaded ? "power" : "arrow.clockwise")
                    .font(.system(size: 29, weight: .semibold)).foregroundStyle(Palette.ink)
            }.frame(width: 100, height: 100)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(vpn.canStop ? "Tắt bộ lọc" : vpn.loaded ? "Bật bộ lọc" : "Thử lại")
        .accessibilityIdentifier("vpnPower")
        .disabled(vpn.busy || vpn.status == .disconnecting || (vpn.loaded && !vpn.canStop && selected == 0))
        .onAppear { if !reduceMotion { withAnimation(.easeInOut(duration: 1.7).repeatForever()) { pulse = true } } }
    }

    private func metric(_ value: String, _ label: String) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.system(.title3, design: .rounded, weight: .bold)).monospacedDigit()
                .minimumScaleFactor(0.65).lineLimit(1)
            Text(label).font(.caption).foregroundStyle(.white.opacity(0.85))
        }.frame(maxWidth: .infinity)
    }
}
