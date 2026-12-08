import Foundation

struct QuickOpenEntry: Identifiable, Equatable {
    let url: URL
    let relativePath: String
    /// Pre-lowercased path so the palette can score 40k+ entries per keystroke
    /// without re-lowercasing every candidate.
    let searchKey: String
    var id: URL { url }
}

/// One-shot, folder-wide markdown index for the ⌘P palette. Built on a
/// background queue; noise directories follow the sidebar's skip rules.
enum QuickOpenIndex {
    /// Safety valve only — real libraries are far below this (mad-ai has ~42k
    /// markdown files), so ⌘P can reach every document.
    static let limit = 500_000

    static func build(root: URL) -> [QuickOpenEntry] {
        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        var entries: [QuickOpenEntry] = []
        // /tmp is a symlink on macOS; enumerator results come back resolved,
        // so the prefix must be resolved too or relative paths stay absolute.
        let rootPrefix = root.standardizedFileURL.resolvingSymlinksInPath().path + "/"
        for case let url as URL in enumerator {
            let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]))?
                .isDirectory ?? false
            if isDirectory {
                if FileTreeLoader.shouldSkip(url.lastPathComponent) {
                    enumerator.skipDescendants()
                }
                continue
            }
            guard FileNode.isMarkdownPath(url) else { continue }
            var relative = url.standardizedFileURL.resolvingSymlinksInPath().path
            if relative.hasPrefix(rootPrefix) {
                relative = String(relative.dropFirst(rootPrefix.count))
            }
            entries.append(QuickOpenEntry(url: url, relativePath: relative,
                                          searchKey: relative.lowercased()))
            if entries.count >= limit { break }
        }
        return entries.sorted {
            $0.relativePath.lowercased() < $1.relativePath.lowercased()
        }
    }
}