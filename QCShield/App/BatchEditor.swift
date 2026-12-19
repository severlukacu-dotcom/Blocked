import SwiftUI

struct BatchEditor: View {
    @ObservedObject var store: GroupStore
    let source: BlockGroup
    @Environment(\.dismiss) private var dismiss
    @State private var action = BatchAction.move
    @State private var selected = Set<UUID>()
    @State private var target: UUID?
    @State private var name = ""
    @State private var query = ""
    @State private var confirmDelete = false

    init(store: GroupStore, source: BlockGroup) {
        self.store = store
        self.source = source
        _target = State(initialValue: store.book.personal.first { $0.id != source.id }?.id)
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-PreviewBatch") {
            _selected = State(initialValue: Set(source.visibleEntries.prefix(2).map(\.id)))
        }
        #endif
    }

    private var visible: [DomainRule] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return source.visibleEntries.filter { text.isEmpty || $0.host.localizedCaseInsensitiveContains(text) }
    }
    private var plan: PersonalPlan? {
        PersonalPlan.batch(in: store.book, source: source.id, selection: selected,
                           action: action, target: target, newName: name)
    }
    private var destination: BlockGroup? { target.flatMap { store.group($0) } }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Thao tác", selection: $action) {
                        ForEach(BatchAction.allCases, id: \.self) { item in Text(item.rawValue).tag(item) }
                    }.pickerStyle(.segmented)
                    if action != .delete { targetPicker }
                } header: {
                    Label(source.name, systemImage: source.symbol).textCase(nil)
                } footer: {
                    if action != .delete, let other = destination, other.enabled != source.enabled {
                        Text(other.enabled
                             ? "Nhóm đích đang bật. Các mục được đánh dấu sẽ được chọn để chặn."
                             : "Nhóm đích đang tắt. Các mục chuyển sang sẽ không được chặn bởi nhóm này.")
                    } else if action != .delete && target == nil && !source.enabled {
                        Text("Nhóm mới sẽ tắt giống nhóm nguồn.")
                    }
                }
                selectionList
                if let error = store.failure { Text(error).foregroundStyle(.red) }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Chọn tên miền")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Hủy") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Bỏ chọn") { selected.removeAll() }.disabled(selected.isEmpty)
                }
            }
            .safeAreaInset(edge: .bottom) { summary }
            .alert("Xóa \(selected.count) tên miền?", isPresented: $confirmDelete) {
                Button("Hủy", role: .cancel) {}
                Button("Xóa", role: .destructive) { save() }
            } message: { Text("Chỉ xóa các mục đã chọn khỏi nhóm “\(source.name)”, kể cả mục đang bị ẩn do tìm kiếm.") }
        }
    }

    @ViewBuilder private var targetPicker: some View {
        Picker("Đến nhóm", selection: $target) {
            ForEach(store.book.personal.filter { $0.id != source.id }) { group in
                Text(group.name).tag(Optional(group.id))
            }
            Text("Tạo nhóm mới").tag(nil as UUID?)
        }
        if target == nil {
            TextField("Tên nhóm mới", text: $name)
            let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if store.book.hasName(clean) { Text("Tên nhóm này đã có.").foregroundStyle(.red) }
            if clean.count > 60 { Text("Tên nhóm tối đa 60 ký tự.").foregroundStyle(.red) }
        }
    }

    private var selectionList: some View {
        let rows = visible
        let ids = Set(rows.map(\.id))
        let all = !ids.isEmpty && ids.isSubset(of: selected)
        return Section {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Tìm trong nhóm", text: $query)
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .accessibilityLabel("Xóa tìm kiếm").buttonStyle(.borderless)
                }
            }
            if rows.isEmpty { Text("Không có kết quả").foregroundStyle(.secondary) }
            ForEach(rows) { rule in
                Button {
                    if !selected.insert(rule.id).inserted { selected.remove(rule.id) }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: selected.contains(rule.id) ? "checkmark.circle.fill" : "circle")
                            .font(.title3).foregroundStyle(selected.contains(rule.id) ? Palette.tint : Color.secondary)
                        Text(rule.host).font(.subheadline.monospaced()).foregroundStyle(.primary)
                        Spacer(minLength: 0)
                        if !rule.enabled { Text("Tắt").font(.caption).foregroundStyle(.secondary) }
                    }.contentShape(Rectangle()).frame(minHeight: 32)
                }.buttonStyle(.plain)
                    .accessibilityValue(selected.contains(rule.id) ? "Đã chọn" : "Chưa chọn")
            }
        } header: {
            HStack {
                Text("Đã chọn \(selected.count)/\(source.entries.count)").fontWeight(.semibold)
                Spacer()
                Button(all ? "Bỏ chọn kết quả" : (query.isEmpty ? "Chọn tất cả" : "Chọn kết quả")) {
                    if all { selected.subtract(ids) } else { selected.formUnion(ids) }
                }.disabled(rows.isEmpty)
            }.textCase(nil)
        } footer: {
            let hidden = selected.subtracting(ids).count
            if hidden > 0 { Text("Có \(hidden) mục đã chọn ngoài kết quả tìm kiếm.") }
        }
    }

    private var summary: some View {
        let preview = plan
        let count = preview?.affected ?? 0
        return VStack(spacing: 10) {
            if let skipped = preview?.skipped, skipped > 0 {
                Text("Giữ lại \(skipped) mục trùng ở nhóm nguồn.").font(.footnote).foregroundStyle(.secondary)
            }
            Button {
                if action == .delete { confirmDelete = true } else { save() }
            } label: {
                Text(count == 0 ? action.rawValue : "\(action.rawValue) \(count) tên miền")
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 34)
            }.buttonStyle(.borderedProminent).tint(action == .delete ? Color.red : Palette.tint)
                .disabled(count == 0)
        }
        .padding().background(.regularMaterial)
    }

    private func save() {
        guard let result = plan, result.affected > 0 else { return }
        let verb: String
        switch action {
        case .move: verb = "chuyển"
        case .copy: verb = "sao chép"
        case .delete: verb = "xóa"
        }
        if store.apply(result, notice: "Đã \(verb) \(result.affected) tên miền") { dismiss() }
    }
}
