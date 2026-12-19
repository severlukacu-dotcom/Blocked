import Foundation

@main
enum PolicyTests {
    static func main() throws {
        let file = URL(fileURLWithPath: "Shared/domains.txt")
        let names = try String(contentsOf: file, encoding: .utf8)
            .split(whereSeparator: { $0.isNewline }).map(String.init)
        precondition(Policy.title == "Block My iPhone")
        precondition(Policy.configuration.count == 1 && Policy.configuration["group"] != nil)
        let current = Policy(Policy.configuration, rules: file)
        precondition(current?.zones == names && names.count == 11)
        precondition(Policy(nil, rules: file) == nil)
        precondition(Policy(["group": "unknown"], rules: file) == nil)
        precondition(Policy(Policy.configuration, rules: nil) == nil)

        let previous: [String: Any] = ["domains": names, "includeSubdomains": false]
        precondition(Policy(previous, rules: file)?.zones == names)
        let partial: [String: Any] = ["domains": Array(names.dropFirst()), "includeSubdomains": false]
        precondition(Policy(partial, rules: file) == nil)
        let broad: [String: Any] = ["domains": names, "includeSubdomains": true]
        precondition(Policy(broad, rules: file) == nil)
        print("Single group, complete rules and legacy profile checks passed")
    }
}
