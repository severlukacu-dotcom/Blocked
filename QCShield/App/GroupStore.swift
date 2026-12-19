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
            do { book = try RuleBook.read(at: url) }
            catch {
                book = RuleBook(groups: [])
                readFailed = true
                failure = "Không đọc được danh sách đã lưu. Mở lại ứng dụng để thử lại. Dữ liệu cũ vẫn được giữ."
            }
        } else {
            book = RuleBook.defaults()
        }
    }

    func group(_ id: UUID) -> BlockGroup? { book.groups.first { $0.id == id } }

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
        guard let i = book.groups.firstIndex(where: { $0.id == id }) else { return false }
        return change { edit(&$0.groups[i]) }
    }

    func restoreDefaults() {
        guard var group = RuleBook.defaults().groups.first else {
            failure = "Thiếu danh sách mặc định trong ứng dụng."
            return
        }
        var index = 2
        while book.hasName(group.name) {
            group.name = "Dịch vụ Apple \(index)"
            index += 1
        }
        group.enabled = false
        change { $0.groups.append(group) }
    }
}
