import SwiftUI
import UniformTypeIdentifiers

private struct ModuleDraft: Identifiable {
    let id = UUID()
    let header: ModuleHeader?
}

struct ModuleView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var list = ModuleList(items: [])
    @State private var loaded = false
    @State private var reading = false
    @State private var importing = false
    @State private var draft: ModuleDraft?
    @State private var failure: String?

    private var storage: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("QCShield/modules-v1.json")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    introduction
                    HStack(spacing: 12) {
                        Button { importing = true } label: {
                            Label("Nhập tệp", systemImage: "doc.badge.plus")
                                .frame(maxWidth: .infinity, minHeight: 34)
                        }.buttonStyle(.borderedProminent)
                        Button { draft = ModuleDraft(header: nil) } label: {
                            Label("Dán nội dung", systemImage: "doc.on.clipboard")
                                .frame(maxWidth: .infinity, minHeight: 34)
                        }.buttonStyle(.bordered)
                    }
                    .font(.subheadline.bold()).disabled(!loaded || reading)
                    if reading { ProgressView("Đang đọc tệp…") }
                    if loaded {
                        HStack {
                            Text("Module của bạn").font(.system(.title3, design: .rounded, weight: .bold))
                            Spacer()
                            Text("\(list.items.filter(\.enabled).count)/\(list.items.count) đang bật")
                                .font(.caption.bold()).foregroundStyle(Palette.tint)
                        }
                        if list.items.isEmpty {
                            Text("Nhập tệp hoặc dán nội dung để thêm module đầu tiên.")
                                .foregroundStyle(.secondary).frame(maxWidth: .infinity)
                                .padding(24).background(Palette.panel, in: RoundedRectangle(cornerRadius: 20))
                        }
                        ForEach(list.items) { item in
                            ModuleCard(module: item, setEnabled: { value in
                                change { $0.enable(item.id, value) }
                            }, remove: {
                                change { $0.remove(item.id) }
                            })
                        }
                    } else {
                        Button("Thử đọc lại danh sách") { load() }
                    }
                }.padding(18)
            }
            .background(Palette.page)
            .navigationTitle("Module").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Xong") { dismiss() } } }
            .onAppear { if !loaded { load() } }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
                do { read(try result.get()) }
                catch { failure = error.localizedDescription }
            }
            .sheet(item: $draft) { source in
                ModuleImport(source: source, list: list) { header in
                    var next = list
                    try next.install(header)
                    try next.save(to: storage)
                    list = next
                    draft = nil
                }
            }
            .alert("Không thể cập nhật module", isPresented: Binding(
                get: { failure != nil }, set: { if !$0 { failure = nil } }
            )) { Button("Đóng", role: .cancel) {} } message: { Text(failure ?? "") }
        }.tint(Palette.tint)
    }

    private var introduction: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Mô phỏng trên máy", systemImage: "square.stack.3d.up.fill")
                .font(.system(.title2, design: .rounded, weight: .bold)).foregroundStyle(Palette.mint)
            Text("Chạy thử với album mẫu ngay trong QCShield. Kết quả không ảnh hưởng đến VPN hay ứng dụng khác.")
                .font(.subheadline).foregroundStyle(.white)
            Divider().overlay(Color.white.opacity(0.25))
            Label("Chỉ đọc tên và mô tả. Bỏ qua script và MITM.", systemImage: "lock.fill")
                .font(.footnote).foregroundStyle(Palette.mint)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(20)
        .background(LinearGradient(colors: [Palette.ink, Palette.deep], startPoint: .topLeading,
                                   endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 24))
    }

    private func load() {
        do {
            var next = try ModuleList.load(from: storage)
            #if targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("-PreviewModules") {
                next.enable(ModuleList.example.id, true)
            }
            #endif
            list = next
            loaded = true
        } catch { failure = ModuleHeader.Problem.damaged.localizedDescription }
    }

    private func change(_ apply: (inout ModuleList) -> Void) {
        var next = list
        apply(&next)
        do {
            try next.save(to: storage)
            list = next
        } catch { failure = "Không thể lưu thay đổi trên máy. Vui lòng kiểm tra dung lượng trống." }
    }

    private func read(_ url: URL) {
        reading = true
        Task { @MainActor in
            defer { reading = false }
            do {
                let header = try await Task.detached(priority: .userInitiated) {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    return try ModuleHeader.read(url)
                }.value
                draft = ModuleDraft(header: header)
            } catch { failure = error.localizedDescription }
        }
    }
}

private struct ModuleCard: View {
    let module: LocalModule
    let setEnabled: (Bool) -> Void
    let remove: () -> Void
    @State private var confirming = false
    @State private var scenario = LocalModule.Scenario.photos
    @State private var result: LocalModule.Output?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "photo.on.rectangle.angled").font(.title2.bold())
                    .foregroundStyle(Palette.ink).frame(width: 46, height: 46)
                    .background(Color(red: 1, green: 0.82, blue: 0.29), in: RoundedRectangle(cornerRadius: 14))
                Toggle(isOn: Binding(get: { module.enabled }, set: setEnabled)) {
                    Text(verbatim: module.name).font(.system(.title3, design: .rounded, weight: .bold))
                }.tint(Palette.tint)
            }
            if !module.detail.isEmpty {
                Text(verbatim: module.detail).font(.subheadline).foregroundStyle(.secondary)
            }
            if module.enabled {
                Picker("Tình huống", selection: $scenario) {
                    ForEach(LocalModule.Scenario.allCases) { choice in
                        Text(choice.rawValue).tag(choice)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: scenario) { _ in result = nil }
                Button {
                    result = module.run(scenario)
                } label: {
                    Label(result == nil ? "Chạy thử" : "Chạy lại", systemImage: "play.fill")
                        .font(.headline).frame(maxWidth: .infinity, minHeight: 34)
                }.buttonStyle(.borderedProminent)
                if let result { sample(result) }
            }
            Divider()
            HStack {
                Text(module.enabled ? "Chỉ dùng dữ liệu mẫu" : "Bật để chạy thử trên máy")
                    .font(.footnote).foregroundStyle(.secondary)
                Spacer()
                Button(role: .destructive) { confirming = true } label: {
                    Label("Xóa", systemImage: "trash").font(.subheadline).frame(minHeight: 44)
                }
            }
        }
        .padding(.horizontal, 18).padding(.top, 18).padding(.bottom, 8)
        .background(Palette.panel, in: RoundedRectangle(cornerRadius: 22))
        .onChange(of: module.enabled) { _ in result = nil }
        .alert("Xóa module?", isPresented: $confirming) {
            Button("Hủy", role: .cancel) {}
            Button("Xóa", role: .destructive, action: remove)
        } message: { Text("Xóa “\(module.name)” khỏi QCShield trên máy này?") }
        #if targetEnvironment(simulator)
        .onAppear {
            if ProcessInfo.processInfo.arguments.contains("-PreviewModules") {
                result = module.run(scenario)
            }
        }
        #endif
    }

    @ViewBuilder private func sample(_ output: LocalModule.Output) -> some View {
        switch output {
        case .album(let symbols):
            HStack(spacing: 9) {
                ForEach(symbols.indices, id: \.self) { index in
                    let hue = [Color.orange, Color.teal, Color.indigo][index]
                    Image(systemName: symbols[index]).font(.largeTitle).foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 84)
                        .background(LinearGradient(colors: [hue, hue.opacity(0.5)], startPoint: .topLeading,
                                                   endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 16))
                }
            }.accessibilityElement(children: .ignore).accessibilityLabel("Album mẫu gồm ba hình minh họa")
        case .empty:
            Label("Album mẫu chưa có ảnh.", systemImage: "photo").foregroundStyle(.secondary)
        case .unavailable:
            Label("Lỗi mô phỏng. Không thể tải album mẫu.", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        }
    }
}

private struct ModuleImport: View {
    @Environment(\.dismiss) private var dismiss
    let source: ModuleDraft
    let list: ModuleList
    let install: (ModuleHeader) throws -> Void
    @State private var text = ""
    @State private var parsed: ModuleHeader?
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            Form {
                if let header = source.header ?? parsed {
                    let duplicate = list.match(header.name) != nil
                    Section("Thông tin sẽ lưu") {
                        Text(verbatim: header.name).font(.headline)
                        Text(verbatim: header.detail.isEmpty ? "Không có mô tả" : header.detail)
                            .foregroundStyle(.secondary)
                    }
                    Section {
                        if duplicate {
                            Text("Tên này đã có. Thay thế sẽ cập nhật mô tả và tắt công tắc của module cũ.")
                        }
                        Button(duplicate ? "Thay thế" : "Thêm module") {
                            do { try install(header) }
                            catch { failure = error.localizedDescription }
                        }
                        if source.header == nil {
                            Button("Sửa nội dung") { parsed = nil }
                        }
                    } footer: {
                        Text("Chỉ tên và mô tả được nhập. Các lệnh, script và cấu hình MITM sẽ bị bỏ qua.")
                    }
                } else {
                    Section {
                        TextEditor(text: $text)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .font(.system(.body, design: .monospaced)).frame(minHeight: 160)
                            .accessibilityLabel("Nội dung module")
                    } header: {
                        Text("Dán nội dung tệp văn bản")
                    } footer: {
                        Text(verbatim: "#!name=Album của tôi\n#!desc=Thử album mẫu trên máy")
                    }
                    Button("Xem trước") {
                        do { parsed = try ModuleHeader.parse(text) }
                        catch { failure = error.localizedDescription }
                    }.disabled(text.isEmpty)
                }
            }
            .navigationTitle((source.header ?? parsed) == nil ? "Dán nội dung" : "Xem trước")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Hủy") { dismiss() } } }
            .alert("Chưa nhập được module", isPresented: Binding(
                get: { failure != nil }, set: { if !$0 { failure = nil } }
            )) { Button("Đóng", role: .cancel) {} } message: { Text(failure ?? "") }
        }
    }
}
