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
    case tools
    var id: String {
        switch self {
        case .group(let g): return "g" + (g?.id.uuidString ?? "new")
        case .domains(let g, let d): return "d" + (g?.id.uuidString ?? "new") + (d?.id.uuidString ?? "add")
        case .batch(let g): return "batch" + g.id.uuidString
        case .backup: return "backup"
        case .tools: return "tools"
        }
    }
}

struct Dashboard: View {
    @StateObject private var vpn = TunnelManager()
    @StateObject private var store = GroupStore()
    @Environment(\.scenePhase) private var phase
    @State private var sheet: Editor?
    @State private var search = ""
    @State private var folded = Set<UUID>()
    @State private var confirmation: [String]?
    @State private var deleting: BlockGroup?
    @State private var removing: (UUID, DomainRule)?
    @State private var showRemove = false

    private var chosen: [String] { store.book.active }
    private var query: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var filtered: [BlockGroup] {
        store.book.groups.filter { $0.matches(query) }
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
                    case .tools: ToolsView(vpn: vpn, store: store)
                    }
                }
                .alert(vpn.canStop ? "Áp dụng thay đổi?" : "Bật bộ lọc DNS?", isPresented: Binding(
                    get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }
                ), presenting: confirmation) { snapshot in
                    Button("Hủy", role: .cancel) { }
                    Button(vpn.canStop ? "Kết nối lại" : "Bật bộ lọc") {
                        Task { await vpn.start(domains: snapshot) }
                    }
                } message: { snapshot in
                    Text("\(snapshot.count) tên miền cùng các miền con sẽ bị chặn. " +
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
            await vpn.refresh()
            #if targetEnvironment(simulator)
            let args = ProcessInfo.processInfo.arguments
            if args.contains("-PreviewBatch"), let group = store.book.personal.first { sheet = .batch(group) }
            if args.contains("-PreviewBackup") { sheet = .backup }
            #endif
        }
        .onChange(of: phase) { state in
            if state == .active { Task { await vpn.refresh() } }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NEVPNStatusDidChange)) { _ in
            vpn.updateStatus()
        }
        .onReceive(Timer.publish(every: 3, on: .main, in: .common).autoconnect()) { _ in
            if phase == .active { vpn.updateCounts() }
        }
    }

    private var content: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.shield.fill").font(.title2)
                        .foregroundStyle(Palette.tint)
                    Text("QCShield").font(.system(.title2, design: .rounded, weight: .bold))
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
                StatusPanel(vpn: vpn, selected: chosen.count, groupCount: store.book.activeGroupCount) {
                    confirmation = chosen
                }
                HStack(spacing: 10) {
                    action("Thêm tên miền", "plus.circle.fill") {
                        sheet = .domains(store.book.addTarget, nil)
                    }
                    action("Tạo nhóm", "folder.badge.plus") { sheet = .group(nil) }
                }
                HStack {
                    Text("Nhóm chặn").font(.system(.title3, design: .rounded, weight: .bold))
                    Text("\(store.book.groups.count)").font(.caption.bold()).foregroundStyle(Palette.tint)
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(Palette.tint.opacity(0.12), in: Capsule())
                    Spacer()
                    if !store.book.personal.isEmpty && query.isEmpty {
                        Button(folded.count == 0 ? "Thu gọn" : "Mở tất cả") {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                folded = folded.isEmpty ? Set(store.book.personal.map(\.id)) : []
                            }
                        }.font(.subheadline)
                    }
                }.padding(.top, 6)
                if !store.book.personal.isEmpty || !query.isEmpty {
                    HStack(spacing: 9) {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("Tìm nhóm hoặc tên miền", text: $search)
                            .autocorrectionDisabled().textInputAutocapitalization(.never)
                        if !search.isEmpty {
                            Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }
                                .accessibilityLabel("Xóa tìm kiếm")
                        }
                    }
                    .padding(.horizontal, 14).frame(minHeight: 46)
                    .background(Palette.panel, in: RoundedRectangle(cornerRadius: 15))
                }
                if filtered.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "folder.badge.questionmark").font(.largeTitle).foregroundStyle(.secondary)
                        Text(store.book.groups.isEmpty ? "Chưa có nhóm chặn" : "Không có kết quả").font(.headline)
                        if store.book.groups.isEmpty {
                            Button("Tạo nhóm đầu tiên") { sheet = .group(nil) }
                        } else { Button("Xóa tìm kiếm") { search = "" } }
                    }
                    .frame(maxWidth: .infinity).padding(28)
                    .background(Palette.panel, in: RoundedRectangle(cornerRadius: 20))
                }
                ForEach(filtered) { group in
                    if group.isBuiltIn {
                        BuiltInCard(group: group, setEnabled: store.setBuiltIn)
                    } else {
                        GroupCard(store: store, group: group, query: query,
                                  expanded: !query.isEmpty || !folded.contains(group.id),
                                  fold: {
                            if !query.isEmpty { search = ""; folded.insert(group.id); return }
                            withAnimation(.easeInOut(duration: 0.2)) {
                                if !folded.insert(group.id).inserted { folded.remove(group.id) }
                            }
                        }, edit: { sheet = $0 }, deleteGroup: { deleting = group },
                                  deleteRule: { removing = (group.id, $0); showRemove = true })
                    }
                }
                Text(store.book.personal.isEmpty
                    ? "Nhấn Tạo nhóm để quản lý danh sách tên miền riêng."
                    : "Chọn nhóm và tên miền cần chặn. Quy tắc của miền cha bao gồm cả các miền con.")
                    .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4)
                Button { sheet = .backup } label: {
                    Label("Sao lưu và khôi phục", systemImage: "externaldrive.fill")
                        .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 28)
            .frame(maxWidth: 680).frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await vpn.refresh() }
        .background(Palette.page.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) { feedback }
        .safeAreaInset(edge: .bottom) {
            if vpn.status == .connected && vpn.hasChanges(chosen) && !vpn.busy {
                Button {
                    if chosen.isEmpty { vpn.stop() } else { confirmation = chosen }
                } label: {
                    Label(chosen.isEmpty ? "Không còn quy tắc · Tắt VPN" : "Áp dụng thay đổi",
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
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.semibold)).multilineTextAlignment(.center)
                .padding(.horizontal, 5).padding(.vertical, 9)
                .frame(maxWidth: .infinity, minHeight: 53)
                .background(Palette.panel, in: RoundedRectangle(cornerRadius: 16))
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
        case .connected: return "VPN đã bật"
        case .connecting, .reasserting: return "Đang kết nối"
        case .disconnecting: return "Đang tắt"
        default: return "Bộ lọc đang tắt"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 9) {
                    HStack(spacing: 7) {
                        Circle().fill(live ? Palette.mint : Color.white.opacity(0.6)).frame(width: 8, height: 8)
                        Text("DNS CỤC BỘ").font(.caption.bold()).tracking(1.5)
                    }.foregroundStyle(Palette.mint)
                    Text(title).font(.system(.title2, design: .rounded, weight: .bold))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Button {
                    if vpn.canStop { vpn.stop() }
                    else if !vpn.loaded { Task { await vpn.refresh() } }
                    else { start() }
                } label: {
                    Image(systemName: vpn.loaded ? "power" : "arrow.clockwise")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(Palette.ink).frame(width: 62, height: 62)
                        .background(live ? Palette.mint : Color.white, in: Circle())
                        .overlay(Circle().stroke(.white.opacity(0.22), lineWidth: 1).padding(-6))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(vpn.canStop ? "Tắt bộ lọc" : vpn.loaded ? "Bật bộ lọc" : "Thử lại")
                .accessibilityIdentifier("vpnPower")
                .disabled(vpn.busy || vpn.status == .disconnecting || (vpn.loaded && !vpn.canStop && selected == 0))
                .padding(6)
            }
            Divider().overlay(.white.opacity(0.18))
            HStack(alignment: .top, spacing: 6) {
                metric("\(groupCount)", "Nhóm chọn")
                metric("\(selected)", "Tên miền")
                metric(vpn.counts.map { $0.blocked.formatted() } ?? "–", "Đã chặn")
            }
            if live && (vpn.counts == nil || vpn.needsRestart || (vpn.counts?.writeErrors ?? 0) > 0) {
                Text(vpn.label).font(.footnote)
            } else if selected == 0 && !live {
                Text("Chọn ít nhất một tên miền để bật bộ lọc.").font(.footnote)
            }
        }
        .foregroundStyle(.white)
        .padding(21)
        .background {
            ZStack {
                LinearGradient(colors: [Palette.ink, Palette.deep], startPoint: .topLeading, endPoint: .bottomTrailing)
                GeometryReader { proxy in
                    ZStack {
                        ForEach(0..<4, id: \.self) { index in
                            Circle().stroke(Palette.mint.opacity(0.11), lineWidth: 1)
                                .frame(width: CGFloat(116 + 45 * index), height: CGFloat(116 + 45 * index))
                        }
                    }.position(x: proxy.size.width - 58, y: 58)
                }.accessibilityHidden(true)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .shadow(color: Palette.ink.opacity(0.12), radius: 10, y: 6)
    }
    private func metric(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(.system(.title2, design: .rounded, weight: .semibold)).monospacedDigit()
                .minimumScaleFactor(0.65).lineLimit(1)
            Text(label).font(.caption).foregroundStyle(.white.opacity(0.8))
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
