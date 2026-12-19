import SwiftUI

/// A separate row prevents the preset's entries, menus and accessibility
/// text from being created even when all personal groups are expanded.
struct BuiltInCard: View {
    let group: BlockGroup
    @ObservedObject var access: LicenseStore
    let setEnabled: (Bool) -> Void
    let open: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: open) {
                HStack(spacing: 12) {
                    Image(systemName: access.unlocked ? "checkmark.shield.fill" : "lock.shield.fill")
                        .font(.system(size: 23)).foregroundStyle(access.unlocked ? Palette.tint : Color.orange)
                        .frame(width: 46, height: 48)
                        .background((access.unlocked ? Palette.tint : Color.orange).opacity(0.13),
                                    in: RoundedRectangle(cornerRadius: 15))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(BlockGroup.builtInName).font(.headline)
                        Group {
                            if access.unlocked { KeyCountdown(access: access) }
                            else { Text(access.label) }
                        }.font(.caption.weight(.medium)).foregroundStyle(Palette.tint)
                        if access.unlocked && group.enabled && group.selected.count < group.entries.count {
                            Text("Tắt rồi bật lại để chọn cả nhóm.").font(.caption).foregroundStyle(.secondary)
                        }
                    }.multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            if access.unlocked {
                Toggle(BlockGroup.builtInName, isOn: Binding(get: { group.enabled }, set: setEnabled))
                    .labelsHidden().toggleStyle(.switch)
            } else {
                Button(action: open) {
                    Image(systemName: "key.fill").font(.headline).frame(width: 49, height: 40)
                        .foregroundStyle(Palette.tint).background(Palette.tint.opacity(0.10), in: Capsule())
                }.accessibilityLabel("Nhập key kích hoạt")
            }
        }
        .accessibilityIdentifier("builtInGroup")
        .padding(15)
        .background(Palette.panel, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(Palette.tint.opacity(0.15)))
    }
}

struct GroupCard: View {
    let unlocked: Bool
    @ObservedObject var store: GroupStore
    let group: BlockGroup
    let query: String
    let expanded: Bool
    let fold: () -> Void
    let edit: (Editor) -> Void
    let deleteGroup: () -> Void
    let deleteRule: (DomainRule) -> Void

    private var entries: [DomainRule] {
        if query.isEmpty || group.name.localizedCaseInsensitiveContains(query) { return group.visibleEntries }
        return group.visibleEntries.filter { $0.host.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                Button(action: fold) {
                    HStack(spacing: 10) {
                        Image(systemName: group.symbol).font(.headline)
                            .frame(width: 39, height: 39)
                            .foregroundStyle(group.enabled ? Palette.tint : Color.secondary)
                            .background(Palette.tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(group.name).font(.headline).foregroundStyle(.primary)
                                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                            Text(group.enabled ? "\(group.selected.count)/\(group.entries.count) tên miền" : "Đã tắt nhóm")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Image(systemName: "chevron.down").font(.caption2.bold())
                            .rotationEffect(.degrees(expanded ? 0 : -90)).foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(expanded ? "Thu gọn" : "Xem tên miền")
                Toggle(group.name, isOn: Binding(get: { group.enabled }, set: { value in
                    store.update(group.id) { $0.enabled = value }
                })).labelsHidden().accessibilityLabel("Chọn nhóm \(group.name)")
                Menu {
                    Button { edit(.domains(group, nil)) } label: { Label("Thêm tên miền", systemImage: "plus") }
                    if !group.entries.isEmpty {
                        Button { edit(.batch(group)) } label: {
                            Label("Chọn nhiều tên miền", systemImage: "checklist")
                        }
                    }
                    Button { edit(.group(group)) } label: { Label("Sửa nhóm", systemImage: "pencil") }
                    Button { selectAll(true) } label: { Label("Bật mọi tên miền", systemImage: "checkmark.circle") }
                    Button { selectAll(false) } label: { Label("Tắt mọi tên miền", systemImage: "circle") }
                    Button(role: .destructive, action: deleteGroup) { Label("Xóa nhóm", systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.title3).frame(width: 34, height: 44)
                }.accessibilityLabel("Tùy chọn nhóm \(group.name)")
            }
            .padding(.leading, 14).padding(.trailing, 8).padding(.vertical, 12)
            if expanded {
                Divider()
                LazyVStack(spacing: 0) {
                    ForEach(entries) { entry in
                        row(entry)
                        Divider().padding(.leading, 16)
                    }
                }
                Button { edit(.domains(group, nil)) } label: {
                    Label("Thêm vào nhóm", systemImage: "plus")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
            }
        }
        .background(Palette.panel, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func selectAll(_ selected: Bool) {
        store.update(group.id) { target in
            for i in target.entries.indices { target.entries[i].enabled = selected }
        }
    }

    private func row(_ entry: DomainRule) -> some View {
        HStack(spacing: 6) {
            Button {
                store.update(group.id) { target in
                    if let index = target.entries.firstIndex(where: { $0.id == entry.id }) {
                        target.entries[index].enabled.toggle()
                    }
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: entry.enabled ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(entry.enabled && group.enabled ? Palette.tint : Color.secondary)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(entry.host).font(.system(.subheadline, design: .monospaced))
                            .foregroundStyle(group.enabled && entry.enabled ? Color.primary : Color.secondary)
                            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        if (!entry.enabled || !group.enabled),
                           let parent = store.book.permitted(unlocked).coverageLabel(for: entry.host, excluding: entry.id) {
                            Text("Vẫn nằm trong quy tắc \(parent)").font(.caption)
                                .foregroundStyle(.secondary).multilineTextAlignment(.leading)
                        }
                    }
                    Spacer(minLength: 0)
                }.contentShape(Rectangle()).frame(minHeight: 46)
            }
            .buttonStyle(.plain)
            .accessibilityValue(entry.enabled ? "Đã chọn" : "Chưa chọn")
            Menu {
                Button { edit(.domains(group, entry)) } label: { Label("Sửa tên miền", systemImage: "pencil") }
                Button(role: .destructive) { deleteRule(entry) } label: { Label("Xóa tên miền", systemImage: "trash") }
            } label: {
                Image(systemName: "ellipsis").frame(width: 40, height: 44).foregroundStyle(.secondary)
            }.accessibilityLabel("Tùy chọn \(entry.host)")
        }
        .padding(.leading, 16).padding(.trailing, 6).padding(.vertical, 2)
    }
}

private struct BatchField: View {
    @Binding var text: String
    let batch: DomainBatch
    var body: some View {
        Section {
            TextField("example.com\nhttps://news.example.org/bai-viet", text: $text, axis: .vertical)
                .lineLimit(4...9).font(.system(.body, design: .monospaced))
                .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            if !batch.invalid.isEmpty {
                Label("Mục không hợp lệ ở vị trí " + batch.invalid.prefix(6).map { String($0) }.joined(separator: ", "),
                      systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.red)
            }
            if !batch.hosts.isEmpty || batch.repeated > 0 {
                Text("\(batch.hosts.count) tên miền mới · \(batch.repeated) mục trùng")
                    .font(.subheadline.weight(.medium)).foregroundStyle(Palette.tint)
                ForEach(Array(batch.hosts.prefix(4)), id: \.self) { host in
                    Text(host).font(.footnote.monospaced()).foregroundStyle(.secondary)
                }
            }
        } header: { Text("Tên miền hoặc liên kết") }
        footer: {
            Text("Mỗi mục một dòng hoặc ngăn bằng dấu phẩy. Ứng dụng bỏ đường dẫn, bỏ trùng trong nhóm và chặn cả miền con.")
        }
    }
}

struct GroupEditor: View {
    @ObservedObject var store: GroupStore
    let group: BlockGroup?
    @State private var name: String
    @State private var symbol: String
    @State private var input = ""
    @Environment(\.dismiss) private var dismiss

    init(store: GroupStore, group: BlockGroup?) {
        self.store = store
        self.group = group
        _name = State(initialValue: group?.name ?? "")
        _symbol = State(initialValue: group?.symbol ?? BlockGroup.symbols[0])
    }

    private var clean: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var taken: Bool { store.book.hasName(clean, except: group?.id) }
    private var batch: DomainBatch { DomainBatch(input) }

    var body: some View {
        NavigationStack {
            Form {
                Section("Tên nhóm") {
                    TextField("Ví dụ: Mạng xã hội", text: $name)
                    if taken { Text("Tên nhóm này đã có.").foregroundStyle(.red) }
                    if clean.count > 60 { Text("Tên nhóm tối đa 60 ký tự.").foregroundStyle(.red) }
                }
                Section("Biểu tượng") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 54))], spacing: 12) {
                        ForEach(BlockGroup.symbols, id: \.self) { item in
                            Button { symbol = item } label: {
                                Image(systemName: item).font(.title3).frame(width: 48, height: 48)
                                    .foregroundStyle(item == symbol ? Palette.ink : Palette.tint)
                                    .background(item == symbol ? Palette.mint : Palette.tint.opacity(0.10), in: Circle())
                            }.buttonStyle(.plain).accessibilityAddTraits(item == symbol ? .isSelected : [])
                        }
                    }.padding(.vertical, 6)
                }
                if group == nil { BatchField(text: $input, batch: batch) }
                if let error = store.failure { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle(group == nil ? "Tạo nhóm chặn" : "Sửa nhóm")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Hủy") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(group == nil ? "Tạo" : "Lưu") { save() }
                        .disabled(clean.isEmpty || clean.count > 60 || taken || !batch.invalid.isEmpty)
                }
            }
        }
    }

    private func save() {
        let success: Bool
        if let group = group {
            success = store.update(group.id) { $0.name = clean; $0.symbol = symbol }
        } else {
            let created = BlockGroup(name: clean, symbol: symbol, entries: batch.hosts.map { DomainRule(host: $0) })
            success = store.change { $0.addPersonal(created) }
        }
        if success { dismiss() }
    }
}

struct DomainEditor: View {
    @ObservedObject var store: GroupStore
    let rule: DomainRule?
    @State private var groupID: UUID?
    @State private var newName = ""
    @State private var input: String
    @Environment(\.dismiss) private var dismiss

    init(store: GroupStore, group: BlockGroup?, rule: DomainRule?) {
        self.store = store
        self.rule = rule
        _groupID = State(initialValue: group?.isBuiltIn == false ? group?.id : nil)
        _newName = State(initialValue: store.book.personal.isEmpty ? "Cá nhân" : "")
        _input = State(initialValue: rule?.host ?? "")
    }
    private var current: BlockGroup? { groupID.flatMap { store.group($0) } }
    private var clean: String { newName.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var batch: DomainBatch {
        let existing = current?.entries.filter { $0.id != rule?.id }.map(\.host) ?? []
        return DomainBatch(input, excluding: Set(existing))
    }
    private var canSave: Bool {
        let result = batch
        if !result.invalid.isEmpty || result.hosts.isEmpty { return false }
        if rule != nil && (result.hosts.count != 1 || result.repeated != 0) { return false }
        if groupID != nil { return current != nil }
        return !clean.isEmpty && clean.count <= 60 && !store.book.hasName(clean)
    }
    var body: some View {
        NavigationStack {
            Form {
                if rule == nil {
                    Section("Nhóm chặn") {
                        Picker("Thêm vào", selection: $groupID) {
                            ForEach(store.book.personal) { group in
                                Text(group.name).tag(Optional(group.id))
                            }
                            Text("Tạo nhóm mới").tag(nil as UUID?)
                        }
                        if groupID == nil {
                            TextField("Tên nhóm mới", text: $newName)
                            if store.book.hasName(clean) { Text("Tên nhóm này đã có.").foregroundStyle(.red) }
                            if clean.count > 60 { Text("Tên nhóm tối đa 60 ký tự.").foregroundStyle(.red) }
                        }
                    }
                }
                BatchField(text: $input, batch: batch)
                if rule != nil && batch.hosts.count > 1 { Text("Chỉ nhập một tên miền khi sửa.").foregroundStyle(.red) }
                if current?.enabled == false {
                    Label("Nhóm đang tắt. Bật nhóm trên màn hình chính để sử dụng các quy tắc này.", systemImage: "info.circle")
                }
                if let error = store.failure { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle(rule == nil ? "Thêm tên miền" : "Sửa tên miền")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Hủy") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(rule == nil ? "Thêm" : "Lưu") { save() }.disabled(!canSave)
                }
            }
        }
    }

    private func save() {
        guard canSave else { return }
        let names = batch.hosts
        let added = names.map { DomainRule(host: $0) }
        let success: Bool
        if let groupID = groupID {
            success = store.update(groupID) { group in
                if let rule = rule, let index = group.entries.firstIndex(where: { $0.id == rule.id }) {
                    group.entries[index].host = names[0]
                } else if rule == nil {
                    group.entries.insert(contentsOf: added, at: 0)
                }
            }
        } else {
            let group = BlockGroup(name: clean, entries: added)
            success = store.change { $0.addPersonal(group) }
        }
        if success { dismiss() }
    }
}
