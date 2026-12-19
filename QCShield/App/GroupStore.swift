import SwiftUI

@MainActor
final class GroupStore: ObservableObject {
    @Published private(set) var book: RuleBook
    @Published var failure: String?
    private let url: URL
    private var readFailed = false

    init() {
        url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("QCShield/groups-v1.json")
        if FileManager.default.fileExists(atPath: url.path) {
            do {
                var saved = try RuleBook.read(at: url)
                let migrating = saved.builtIn == nil
                if migrating { saved.migrate() }
                book = saved
                if migrating && saved.builtIn != nil {
                    do { try saved.store(at: url) }
                    catch { failure = "Chưa lưu được bản nâng cấp. Dữ liệu gốc vẫn còn trên máy." }
                }
            }
            catch {
                book = RuleBook(groups: [])
                readFailed = true
                failure = "Không đọc được danh sách đã lưu. Mở lại ứng dụng để thử lại. Dữ liệu cũ vẫn được giữ."
            }
        } else {
            book = RuleBook.defaults()
        }
    }

    func group(_ id: UUID) -> BlockGroup? { book.personal.first { $0.id == id } }

    @discardableResult
    func change(_ edit: (inout RuleBook) -> Void) -> Bool {
        guard !readFailed else {
            failure = "Danh sách đang ở chế độ chỉ đọc. Hãy mở lại ứng dụng."
            return false
        }
        var next = book
        edit(&next)
        do {
            try next.store(at: url)
            book = next
            return true
        } catch {
            failure = "Không lưu được danh sách trên thiết bị. \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    func update(_ id: UUID, _ edit: (inout BlockGroup) -> Void) -> Bool {
        guard group(id) != nil else { return false }
        return change { $0.editPersonal(id, edit) }
    }

    func setBuiltIn(_ enabled: Bool) {
        change { $0.setBuiltIn(enabled) }
    }
}
