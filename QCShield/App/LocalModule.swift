import Foundation

/// Header-only imports. The app never retains the source, URLs or directives.
struct ModuleHeader: Equatable, Sendable {
    static let byteLimit = 1_048_576
    let name: String
    let detail: String

    enum Problem: Error, LocalizedError {
        case size, format, name, detail, duplicate, tooMany, damaged
        var errorDescription: String? {
            switch self {
            case .size: return "Tệp quá lớn. Chọn tệp văn bản tối đa 1 MB."
            case .format: return "Hãy chọn tệp văn bản UTF-8 có dòng #!name ở đầu."
            case .name: return "Nhập tên từ 1 đến 80 ký tự sau #!name= ở đầu tệp."
            case .detail: return "Mô tả tối đa 500 ký tự trên một dòng."
            case .duplicate: return "Mỗi tệp chỉ có một tên và một mô tả. Hãy kiểm tra phần đầu tệp."
            case .tooMany: return "Đã đủ 100 module. Hãy xóa một module trước khi thêm."
            case .damaged: return "Không thể đọc danh sách module. Dữ liệu trên máy vẫn được giữ."
            }
        }
    }

    static func read(_ url: URL) throws -> ModuleHeader {
        guard url.isFileURL else { throw Problem.format }
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true else { throw Problem.format }
        guard (info.fileSize ?? 0) <= byteLimit else { throw Problem.size }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var data = Data()
        while let part = try file.read(upToCount: min(65536, byteLimit + 1 - data.count)), !part.isEmpty {
            data.append(part)
            if data.count > byteLimit { throw Problem.size }
        }
        guard let text = String(data: data, encoding: .utf8) else { throw Problem.format }
        return try parse(text)
    }

    static func parse(_ text: String) throws -> ModuleHeader {
        guard text.utf8.count <= byteLimit else { throw Problem.size }
        guard !text.utf8.contains(0) else { throw Problem.format }
        var name: String?
        var detail: String?
        var repeated = false
        // Only the leading comment block is eligible. A later section can never
        // supply metadata, even if it contains strings resembling a header.
        text.enumerateLines { line, stop in
            let clean = line.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "\u{FEFF}")))
            if clean.isEmpty || clean.hasPrefix(";") || clean.hasPrefix("//") { return }
            guard clean.hasPrefix("#") else { stop = true; return }
            guard clean.hasPrefix("#!"), let split = clean.firstIndex(of: "=") else { return }
            let field = clean[..<split].dropFirst(2).trimmingCharacters(in: .whitespaces).lowercased()
            let value = clean[clean.index(after: split)...].trimmingCharacters(in: .whitespaces)
            switch field {
            case "name":
                if name != nil { repeated = true; stop = true }
                name = value
            case "desc", "description":
                if detail != nil { repeated = true; stop = true }
                detail = value
            default: break
            }
        }
        guard !repeated else { throw Problem.duplicate }
        return try ModuleHeader(name: name ?? "", detail: detail ?? "")
    }

    init(name: String, detail: String) throws {
        let invalid = CharacterSet.controlCharacters.union(.newlines)
            .union(CharacterSet(charactersIn: "\u{202A}\u{202B}\u{202C}\u{202D}\u{202E}\u{2066}\u{2067}\u{2068}\u{2069}"))
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty,
              name.count <= 80, name.utf8.count <= 512, name.rangeOfCharacter(from: invalid) == nil else { throw Problem.name }
        guard detail.count <= 500, detail.utf8.count <= 3072,
              detail.rangeOfCharacter(from: invalid) == nil else { throw Problem.detail }
        self.name = name
        self.detail = detail
    }
}

struct LocalModule: Identifiable, Codable, Equatable {
    let id: UUID
    let name: String
    let detail: String
    var enabled = false

    /// All scenarios are local fixtures. Nothing from an imported module
    /// controls the result or passes into the DNS or license configuration.
    enum Scenario: String, CaseIterable, Identifiable {
        case photos = "Có ảnh"
        case empty = "Trống"
        case unavailable = "Lỗi mẫu"
        var id: Self { self }
    }
    enum Output: Equatable {
        case album([String]), empty, unavailable
    }
    func run(_ scenario: Scenario) -> Output? {
        guard enabled else { return nil }
        switch scenario {
        case .photos: return .album(["sun.max.fill", "mountain.2.fill", "moon.stars.fill"])
        case .empty: return .empty
        case .unavailable: return .unavailable
        }
    }
}

struct ModuleList {
    private(set) var items: [LocalModule]

    static let example = LocalModule(id: UUID(), name: "Locket", detail: "Thử hiển thị album bằng dữ liệu mẫu trên máy.")

    init(items: [LocalModule] = [example]) { self.items = items }

    func match(_ name: String) -> LocalModule? {
        items.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    mutating func install(_ header: ModuleHeader) throws {
        let existing = match(header.name)
        guard existing != nil || items.count < 100 else { throw ModuleHeader.Problem.tooMany }
        let new = LocalModule(id: existing?.id ?? UUID(), name: header.name, detail: header.detail)
        items.removeAll { $0.id == new.id }
        items.insert(new, at: 0)
    }

    mutating func enable(_ id: UUID, _ enabled: Bool) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].enabled = enabled
    }

    mutating func remove(_ id: UUID) { items.removeAll { $0.id == id } }

    func save(to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(items)
        try data.write(to: url, options: .atomic)
    }

    static func load(from url: URL) throws -> ModuleList {
        guard FileManager.default.fileExists(atPath: url.path) else { return ModuleList() }
        let modules = try JSONDecoder().decode([LocalModule].self, from: Data(contentsOf: url))
        guard modules.count <= 100, Set(modules.map(\.id)).count == modules.count else { throw ModuleHeader.Problem.damaged }
        for m in modules { _ = try ModuleHeader(name: m.name, detail: m.detail) }
        return ModuleList(items: modules)
    }
}
