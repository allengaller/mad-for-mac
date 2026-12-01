import Foundation

/// Pure helpers for the sidebar tree: flattening the visible rows and moving
/// the ↑/↓ selection. Extracted from AppState so the logic is unit-testable
/// without SwiftUI or a live filesystem.
enum TreeNavigation {
    /// Visible nodes in depth-first order: `root` is not included; each of its
    /// children is listed, and folders contribute their children only while
    /// they are expanded.
    static func flattenVisible(root: FileNode, expanded: Set<URL>) -> [FileNode] {
        var out: [FileNode] = []
        appendVisible(root, expanded: expanded, into: &out)
        return out
    }

    private static func appendVisible(_ node: FileNode, expanded: Set<URL>,
                                      into out: inout [FileNode]) {
        guard node.isFolder, expanded.contains(node.url) else { return }
        for child in node.children ?? [] {
            out.append(child)
            if child.isFolder { appendVisible(child, expanded: expanded, into: &out) }
        }
    }

    /// Clamped index for one selection step; nil when the list is empty.
    /// Starting from no selection lands on the first item in either direction.
    static func advance(index: Int?, count: Int, delta: Int) -> Int? {
        guard count > 0 else { return nil }
        let current = index ?? -1
        return min(max(current + delta, 0), count - 1)
    }

    /// Markdown files among the currently loaded subtree whose filename
    /// contains `query` (case-insensitive). Empty query returns all of them.
    /// Traversal order is preserved so results follow the tree's sort order.
    static func loadedMarkdownFiles(root: FileNode, matching query: String) -> [FileNode] {
        let needle = query.lowercased()
        var out: [FileNode] = []
        func walk(_ node: FileNode) {
            for child in node.children ?? [] {
                if child.isFolder {
                    walk(child)
                } else if child.kind == .markdown,
                          needle.isEmpty || child.name.lowercased().contains(needle) {
                    out.append(child)
                }
            }
        }
        walk(root)
        return out
    }

    /// Entry document to auto-select after opening a folder: README first,
    /// then index, then whatever markdown comes first (folders skipped).
    static func preferredEntry(in nodes: [FileNode]) -> FileNode? {
        let markdown = nodes.filter { $0.kind == .markdown }
        func base(_ node: FileNode) -> String {
            node.url.deletingPathExtension().lastPathComponent.lowercased()
        }
        return markdown.first { base($0) == "readme" }
            ?? markdown.first { base($0) == "index" }
            ?? markdown.first
    }
}