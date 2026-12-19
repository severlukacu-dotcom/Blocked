import SwiftUI
import UniformTypeIdentifiers

private struct BackupFile: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    let data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw PersonalBackup.Problem.invalid }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct BackupView: View {
    @ObservedObject var store: GroupStore
    @State private var document: BackupFile?
    @State private var exporting = false
    @State private var importing = false
    @State private var busy = false
    @State private var preview: PersonalBackup?
    @State private var error: String?
    @State private var status: String?

    private var groups: [BlockGroup] { store.book.personal }
    private var filename: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmm"
        return "QCShield-" + formatter.string(from: Date())
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 16) {
                    Image(systemName: "externaldrive.fill").font(.title2).foregroundStyle(Palette.mint)
                        .frame(width: 50, height: 50).background(Color.white.opacity(0.12), in: Circle())
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Nhóm cá nhân").font(.headline)
                        Text("\(groups.count) nhóm · \(groups.reduce(0) { $0 + $1.entries.count }) tên miền")
                            .font(.subheadline).foregroundStyle(Palette.mint)
                    }
                }.padding(.vertical, 12).foregroundStyle(.white)
            }.listRowBackground(LinearGradient(colors: [Palette.ink, Palette.deep],
                                                startPoint: .topLeading, endPoint: .bottomTrailing))

            Section {
                Button { export() } label: {
                    Label("Lưu bản sao vào Tệp", systemImage: "square.and.arrow.up")
                }.disabled(groups.isEmpty || busy)
                Button {
                    status = nil
                    importing = true
                } label: {
                    Label("Khôi phục từ Tệp", systemImage: "square.and.arrow.down")
                }.disabled(busy)
                if busy { ProgressView("Đang kiểm tra tệp…") }
                if let status = status {
                    Label(status, systemImage: "checkmark.circle.fill").font(.subheadline).foregroundStyle(Palette.tint)
                }
            } footer: {
                Text("Tệp JSON lưu nhóm cá nhân, biểu tượng và trạng thái bật tắt. Nhóm Block My iPhone và cấu hình VPN không nằm trong tệp. Chỉ lưu tại nơi riêng tư vì tệp không được mã hóa.")
            }

            Section("Cách khôi phục") {
                note("Gộp danh sách", "Bổ sung tên miền còn thiếu vào nhóm cùng tên. Giữ nguyên các lựa chọn hiện tại.", "square.stack.3d.up")
                note("Thay thế", "Dùng các nhóm cá nhân trong tệp thay cho danh sách trên máy. Bạn được xem trước và xác nhận.", "arrow.triangle.2.circlepath")
            }
            Section {
                note("Hoàn tác", "Trên màn hình chính, nhấn mũi tên quay lại để hoàn tác tối đa 10 thay đổi cá nhân trong phiên này.", "arrow.uturn.backward")
            }
        }
        .navigationTitle("Sao lưu và khôi phục").navigationBarTitleDisplayMode(.inline)
        .fileExporter(isPresented: $exporting, document: document, contentType: .json, defaultFilename: filename) { result in
            document = nil
            switch result {
            case .success: status = "Đã lưu bản sao."
            case .failure(let issue): report(issue)
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url): read(url)
            case .failure(let issue): report(issue)
            }
        }
        .sheet(item: $preview) { backup in
            RestoreView(store: store, backup: backup) {
                status = "Đã khôi phục. Kiểm tra các nhóm trên màn hình chính."
            }
        }
        .alert("Không thể xử lý tệp", isPresented: Binding(
            get: { error != nil }, set: { if !$0 { error = nil } }
        )) { Button("Đóng", role: .cancel) {} } message: { Text(error ?? "") }
    }

    private func note(_ title: String, _ detail: String, _ icon: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).foregroundStyle(Palette.tint).frame(width: 24)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.subheadline.bold())
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
        }.padding(.vertical, 5)
    }

    private func report(_ issue: Error) {
        if (issue as? CocoaError)?.code != .userCancelled { error = issue.localizedDescription }
    }

    private func export() {
        let book = store.book
        status = nil
        busy = true
        Task {
            defer { busy = false }
            do {
                let data = try await Task.detached(priority: .userInitiated) { try PersonalBackup.export(book) }.value
                document = BackupFile(data: data)
                exporting = true
            } catch { report(error) }
        }
    }

    private func read(_ url: URL) {
        busy = true
        Task {
            defer { busy = false }
            do {
                preview = try await Task.detached(priority: .userInitiated) {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    return try PersonalBackup.read(url)
                }.value
            } catch { report(error) }
        }
    }
}

private struct RestoreView: View {
    @ObservedObject var store: GroupStore
    let backup: PersonalBackup
    let finished: () -> Void
    @State private var replace = false
    @State private var confirm = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let plan = backup.restore(into: store.book, replacing: replace)
        return NavigationStack {
            List {
                Section {
                    Picker("Cách khôi phục", selection: $replace) {
                        Text("Gộp danh sách").tag(false)
                        Text("Thay thế").tag(true)
                    }.pickerStyle(.segmented)
                    if replace {
                        Label("Thay \(store.book.personal.count) nhóm hiện có bằng \(plan.addedGroups) nhóm trong tệp.", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    } else {
                        LabeledContent("Nhóm mới", value: "\(plan.addedGroups)")
                        LabeledContent("Tên miền mới", value: "\(plan.affected)")
                        LabeledContent("Bỏ qua mục trùng", value: "\(plan.skipped)")
                    }
                } footer: {
                    Text("Block My iPhone giữ nguyên. Nếu VPN đang chạy, hãy áp dụng thay đổi trên màn hình chính.")
                }
                Section("Nội dung bản sao") {
                    ForEach(backup.groups) { group in
                        DisclosureGroup {
                            ForEach(group.visibleEntries) { entry in
                                HStack {
                                    Text(entry.host).font(.footnote.monospaced())
                                    Spacer()
                                    Text(entry.enabled ? "Bật" : "Tắt").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Label(group.name, systemImage: group.symbol)
                                Text("\(group.entries.count) tên miền · \(group.enabled ? "Nhóm bật" : "Nhóm tắt")")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if let error = store.failure { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("Xem trước bản sao").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Hủy") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(replace ? "Thay thế" : "Gộp") {
                        if replace { confirm = true } else { apply(plan) }
                    }.disabled(!replace && plan.affected == 0 && plan.addedGroups == 0)
                }
            }
            .alert("Thay thế toàn bộ nhóm cá nhân?", isPresented: $confirm) {
                Button("Hủy", role: .cancel) {}
                Button("Thay thế", role: .destructive) { apply(plan) }
            } message: { Text("Các nhóm và tên miền riêng không có trong bản sao sẽ bị xóa khỏi danh sách trên máy.") }
        }
    }

    private func apply(_ plan: PersonalPlan) {
        if store.apply(plan, notice: "Đã khôi phục nhóm cá nhân") {
            finished()
            dismiss()
        }
    }
}
