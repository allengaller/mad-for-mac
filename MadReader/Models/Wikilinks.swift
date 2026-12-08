import Foundation

/// Obsidian-style `[[wikilink]]` support.
///
/// Vaults like mad-ai link with `[[path/to/note|display]]`, which `marked.js`
/// renders as literal text. This rewrites such links into standard Markdown
/// links before rendering, so the reader's navigation delegate can open them
/// in-app. Targets are resolved relative to the document first, then against
/// a folder-wide markdown index (exact path, path suffix, unique basename).
enum Wikilinks {
    /// Rewrite every `[[target]]` / `[[target|display]]` outside code.
    ///
    /// - Parameters:
    ///   - source: Markdown body (frontmatter already stripped).
    ///   - documentURL: the file being rendered.
    ///   - root: the open library folder; `nil` disables index lookup.
    /// Unresolvable targets are left untouched so the text still reads.
    static func rewrite(_ source: String, documentURL: URL, root: URL?) -> String {
        guard source.contains("[[") else { return source }
        let resolver = Resolver(directory: documentURL.deletingLastPathComponent(),
                                index: root.map { MarkdownPathIndex.shared.snapshot(for: $0) })
        var lines: [String] = []
        lines.reserveCapacity(source.count / 40)
        var fence: Fence?
        for rawLine in source.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(rawLine)
            if let parsed = Fence.parse(line) {
                if let open = fence {
                    if parsed.closes(open) { fence = nil }
                } else {
                    fence = parsed
                }
                lines.append(line)
                continue
            }
            lines.append(fence == nil ? rewriteInline(line, resolver: resolver) : line)
        }
        return lines.joined(separator: "\n")
    }

    /// Target resolution for one document, memoized: MOC-style pages repeat
    /// the same targets hundreds of times.
    private final class Resolver {
        let directory: URL
        private let index: MarkdownPathIndex.Snapshot?
        private var cache: [String: URL?] = [:]

        init(directory: URL, index: MarkdownPathIndex.Snapshot?) {
            self.directory = directory
            self.index = index
        }

        func url(for target: String) -> URL? {
            if let cached = cache[target] { return cached }
            let decoded = target.removingPercentEncoding ?? target
            var found: URL?
            if let direct = Wikilinks.existingMarkdown(directory.appendingPathComponent(decoded)) {
                found = direct
            } else {
                found = index?.resolve(decoded)
            }
            cache[target] = found
            return found
        }
    }

    // MARK: - Line scanning

    private struct Fence {
        let marker: Character
        let length: Int
        let info: String

        /// Fence opener/closer at the start of a line, tolerating blockquote
        /// and list markers in front (same shapes `needsMermaid` accepts).
        static func parse(_ line: String) -> Fence? {
            let chars = Array(line)
            var i = 0
            while i < chars.count, chars[i] == " " || chars[i] == "\t" || chars[i] == ">" { i += 1 }
            if i < chars.count, "-*+".contains(chars[i]) || chars[i].isNumber {
                var j = i
                if chars[i].isNumber {
                    while j < chars.count, chars[j].isNumber { j += 1 }
                    if j < chars.count, chars[j] == "." || chars[j] == ")" { j += 1 } else { j = i }
                } else {
                    j += 1
                }
                if j > i, j < chars.count, chars[j] == " " || chars[j] == "\t" { i = j }
            }
            guard i < chars.count, chars[i] == "`" || chars[i] == "~" else { return nil }
            let marker = chars[i]
            var length = 0
            while i < chars.count, chars[i] == marker { length += 1; i += 1 }
            guard length >= 3 else { return nil }
            return Fence(marker: marker, length: length,
                         info: String(chars[i...]).trimmingCharacters(in: .whitespaces))
        }

        /// A closing fence uses the same marker, at least as long, no info string.
        func closes(_ open: Fence) -> Bool {
            marker == open.marker && length >= open.length && info.isEmpty
        }
    }

    /// Rewrite links on one line, leaving inline code spans alone.
    private static func rewriteInline(_ line: String, resolver: Resolver) -> String {
        guard line.contains("[[") else { return line }
        let chars = Array(line)
        var out = ""
        out.reserveCapacity(chars.count)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "`" {
                var run = 0
                while i + run < chars.count, chars[i + run] == "`" { run += 1 }
                var j = i + run
                var closeAt: Int?
                while j < chars.count {
                    if chars[j] == "`" {
                        var r = 0
                        while j + r < chars.count, chars[j + r] == "`" { r += 1 }
                        if r == run { closeAt = j; break }
                        j += r
                    } else {
                        j += 1
                    }
                }
                if let closeAt {
                    out += String(chars[i..<(closeAt + run)])
                    i = closeAt + run
                } else {
                    out += String(chars[i..<(i + run)])
                    i += run
                }
                continue
            }
            if c == "[", i + 1 < chars.count, chars[i + 1] == "[",
               i == 0 || chars[i - 1] != "!" {
                var j = i + 2
                var closeAt: Int?
                while j + 1 < chars.count {
                    if chars[j] == "]" && chars[j + 1] == "]" { closeAt = j; break }
                    if chars[j] == "[" { break }
                    j += 1
                }
                if let closeAt, closeAt > i + 2 {
                    let inner = String(chars[(i + 2)..<closeAt])
                    out += link(for: inner, resolver: resolver)
                    i = closeAt + 2
                    continue
                }
            }
            out.append(c)
            i += 1
        }
        return out
    }

    /// Markdown link for one `[[...]]` body, or the original text when the
    /// target cannot be resolved to a markdown file.
    private static func link(for inner: String, resolver: Resolver) -> String {
        let parts = inner.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
        let rawTarget = parts[0].trimmingCharacters(in: .whitespaces)
        let display = parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespaces) : nil
        // `note#heading` opens the note; in-page anchors are not supported.
        let target = String(rawTarget.split(separator: "#", maxSplits: 1)[0])
            .trimmingCharacters(in: .whitespaces)
        guard !target.isEmpty else { return "[[" + inner + "]]" }
        guard let url = resolver.url(for: target),
              let href = relativeHref(from: resolver.directory, to: url) else {
            return "[[" + inner + "]]"
        }
        let text = (display?.isEmpty == false ? display! : target)
            .replacingOccurrences(of: "]", with: "\\]")
        return "[\(text)](\(href))"
    }

    private static func existingMarkdown(_ url: URL) -> URL? {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
              !isDirectory.boolValue, FileNode.isMarkdownPath(url) else { return nil }
        return url.standardizedFileURL
    }

    /// Percent-encoded path from `directory` to `file`, so marked.js emits an
    /// href that resolves against the reader's `madres://` page base.
    private static func relativeHref(from directory: URL, to file: URL) -> String? {
        let from = directory.standardizedFileURL.resolvingSymlinksInPath().pathComponents
        let to = file.standardizedFileURL.resolvingSymlinksInPath().pathComponents
        var shared = 0
        while shared < from.count, shared < to.count, from[shared] == to[shared] { shared += 1 }
        let up = Array(repeating: "..", count: from.count - shared)
        let down = to[shared...]
        guard !down.isEmpty else { return nil }
        let components = (up + down).map {
            $0.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? $0
        }
        return components.joined(separator: "/")
    }
}

/// Folder-wide markdown path index used to resolve wikilink targets that are
/// not relative to the current document (vault-root paths, bare basenames).
final class MarkdownPathIndex {
    struct Entry {
        /// Lowercased root-relative path without extension.
        let stem: String
        let url: URL
    }

    struct Snapshot {
        /// Exact root-relative path (lowercased, no extension) → file URL.
        let byPath: [String: URL]
        /// File name stem → every file with that name; suffix matching only
        /// scans these candidates instead of the whole index.
        let byName: [String: [Entry]]

        func resolve(_ target: String) -> URL? {
            var key = target.lowercased()
            if key.hasPrefix("./") { key.removeFirst(2) }
            if key.hasSuffix(".md") { key.removeLast(3) }
            guard !key.isEmpty else { return nil }
            if let exact = byPath[key] { return exact }
            let name = (key as NSString).lastPathComponent
            guard let candidates = byName[name] else { return nil }
            if candidates.count == 1 { return candidates[0].url }
            let suffix = "/" + key
            let matches = candidates.filter { $0.stem.hasSuffix(suffix) }
            if matches.isEmpty { return nil }
            return matches.min(by: { $0.stem.count < $1.stem.count })?.url
        }
    }

    static let shared = MarkdownPathIndex()

    private let lock = NSLock()
    private var cache: [String: Snapshot] = [:]

    /// Build (or reuse) the index for `root`. The scan is a single directory
    /// walk, cached for the lifetime of the open folder.
    func snapshot(for root: URL) -> Snapshot {
        let key = root.standardizedFileURL.resolvingSymlinksInPath().path
        lock.lock()
        if let cached = cache[key] {
            lock.unlock()
            return cached
        }
        lock.unlock()
        let built = Self.build(root: root)
        lock.lock()
        cache[key] = built
        lock.unlock()
        return built
    }

    /// Drop every cached index (⌘R, folder switch).
    func invalidate() {
        lock.lock()
        cache.removeAll()
        lock.unlock()
    }

    private static func build(root: URL) -> Snapshot {
        var byPath: [String: URL] = [:]
        var byName: [String: [Entry]] = [:]
        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return Snapshot(byPath: byPath, byName: byName)
        }
        let rootPrefix = root.standardizedFileURL.resolvingSymlinksInPath().path + "/"
        for case let url as URL in enumerator {
            let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false
            if isDirectory {
                if FileTreeLoader.shouldSkip(url.lastPathComponent) { enumerator.skipDescendants() }
                continue
            }
            guard FileNode.isMarkdownPath(url) else { continue }
            var relative = url.standardizedFileURL.resolvingSymlinksInPath().path
            if relative.hasPrefix(rootPrefix) { relative = String(relative.dropFirst(rootPrefix.count)) }
            let file = url.standardizedFileURL
            let path = relative.lowercased()
            let stem = String(path.dropLast(file.pathExtension.count + 1))
            byPath[stem] = file
            let name = file.deletingPathExtension().lastPathComponent.lowercased()
            byName[name, default: []].append(Entry(stem: stem, url: file))
        }
        return Snapshot(byPath: byPath, byName: byName)
    }
}
