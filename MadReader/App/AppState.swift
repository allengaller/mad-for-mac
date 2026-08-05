import Foundation
import SwiftUI

/// Central, observable app state: the currently open folder and selected file.
@MainActor
final class AppState: ObservableObject {
    /// Process-wide singleton so every window shares the same state and a
    /// single source of truth for the currently open folder.
    static let shared = AppState()

    /// The root folder the user opened. `nil` shows the welcome screen.
    @Published var rootFolder: URL? {
        didSet {
            guard rootFolder != oldValue else { return }
            openRoot(rootFolder)
        }
    }

    /// The flat, ordered list of nodes currently visible (expanded) in the tree.
    /// Used for ↑/↓ keyboard navigation.
    @Published private(set) var flatNodes: [FileNode] = []

    /// The currently selected markdown file, if any.
    @Published var selectedFile: FileNode?

    /// Folders currently expanded in the sidebar (by URL).
    @Published var expandedURLs: Set<URL> = []

    /// The root node when a folder is open.
    @Published private(set) var rootNode: FileNode?

    /// Most-recent folders for the welcome screen / menu.
    @Published var recentFolders: [URL] = []

    /// Set true right after opening a root so the first load auto-selects a file.
    private var pendingAutoSelect = false

    private init() {
        recentFolders = BookmarkStore.shared.recentFolders
        if let last = BookmarkStore.shared.lastFolder {
            openRoot(last)
        }
    }

    /// Open a folder from disk (e.g., via ⌘O or drag-drop).
    func open(_ url: URL) {
        rootFolder = url
    }

    private func openRoot(_ url: URL?) {
        guard let url else {
            rootNode = nil
            flatNodes = []
            selectedFile = nil
            expandedURLs = []
            pendingAutoSelect = false
            return
        }
        BookmarkStore.shared.lastFolder = url
        recentFolders = BookmarkStore.shared.recentFolders

        let root = FileNode(url: url, kind: .folder)
        rootNode = root
        // Expand the root by default so its contents are visible immediately.
        expandedURLs = [root.url]
        // Mark that the first successful load should auto-select a markdown file.
        pendingAutoSelect = true
        // Kick off the (async) load; selection happens in the completion callback
        // once children actually exist — this eliminates the old race condition.
        loadChildren(of: root)
        rebuildFlat()
    }

    /// Toggle a folder's expansion, loading its children on first expand.
    func toggle(_ node: FileNode) {
        guard node.isFolder else { return }
        if expandedURLs.contains(node.url) {
            expandedURLs.remove(node.url)
        } else {
            expandedURLs.insert(node.url)
            if !node.isLoaded { loadChildren(of: node) }
        }
        rebuildFlat()
    }

    /// Background-load children, then refresh ordering on the main thread.
    /// On the first load after opening a root, auto-select the first markdown file.
    func loadChildren(of node: FileNode) {
        let url = node.url
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let kids = FileTreeLoader.loadChildren(of: url)
            DispatchQueue.main.async {
                guard let self else { return }
                node.children = kids
                self.rebuildFlat()
                // Bug A fix: only now do children exist, so select here.
                if self.pendingAutoSelect {
                    self.pendingAutoSelect = false
                    self.selectFirstMarkdown()
                }
            }
        }
    }

    /// Rebuild the flattened visible list (depth-first, respecting expansion).
    /// Internal so the sidebar can call it after an expand/collapse toggle.
    func rebuildFlat() {
        guard let root = rootNode else { flatNodes = []; return }
        var out: [FileNode] = []
        appendVisible(root, into: &out)
        flatNodes = out
    }

    private func appendVisible(_ node: FileNode, into out: inout [FileNode]) {
        guard node.isFolder, expandedURLs.contains(node.url) else { return }
        let kids = node.children ?? []
        for child in kids {
            out.append(child)
            if child.isFolder { appendVisible(child, into: &out) }
        }
    }

    private func selectFirstMarkdown() {
        selectedFile = flatNodes.first { $0.kind == .markdown }
    }

    /// Move selection by `delta` among visible markdown files.
    func moveSelection(by delta: Int) {
        guard !flatNodes.isEmpty else { return }
        let md = flatNodes.filter { $0.kind == .markdown }
        guard !md.isEmpty else { return }
        let idx = selectedFile.flatMap { md.firstIndex(of: $0) } ?? -1
        let next = min(max(idx + delta, 0), md.count - 1)
        selectedFile = md[next]
    }
}
