import Foundation

/// Splits a leading YAML frontmatter block (`---` … `---`) off a document.
/// The reader shows the block as a collapsed metadata card instead of
/// rendering raw YAML into the page.
enum Frontmatter {
    struct Split: Equatable {
        let metadata: String?
        let body: String
    }

    static func split(_ source: String) -> Split {
        let normalized = source.replacingOccurrences(of: "\r\n", with: "\n")
        guard normalized.hasPrefix("---\n") else {
            return Split(metadata: nil, body: source)
        }
        let rest = normalized.dropFirst(4)
        var cursor = rest.startIndex

        while cursor < rest.endIndex {
            let lineEnd = rest[cursor...].firstIndex(of: "\n")
            let line = lineEnd.map { rest[cursor..<$0] } ?? rest[cursor...]
            if line == "---" || line == "..." {
                let metadata = String(rest[..<cursor])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let bodyStart = lineEnd.map { rest.index(after: $0) } ?? rest.endIndex
                return Split(metadata: metadata.isEmpty ? nil : metadata,
                             body: String(rest[bodyStart...]))
            }
            guard let end = lineEnd else { break }
            cursor = rest.index(after: end)
        }
        return Split(metadata: nil, body: source)
    }
}