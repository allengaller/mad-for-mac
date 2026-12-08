import Foundation
import SwiftUI

/// Central, observable app state: the currently open folder and selected file.
@MainActor
final class AppState: ObservableObject {
    /// Process-wide singleton so every window shares the same state and a
    /// single source of truth for the currently open folder.
    static let shared = AppState()

    /// The root folder the user opened. `nil` shows the welcome screen.
    /// Set only through `open(_:)` — which also applies the change — so the
    /// value and the loaded tree can never diverge (a didSet would be skipped
    /// for assignments made during init, which silently broke launch-restore).
    @Published var rootFolder: URL?

    /// The flat, ordered list of nodes currently visible (expanded) in the tree.
    /// Used for ↑/↓ keyboard navigation.
    @Published private(set) var flatNodes: [FileNode] = []

    /// The currently selected markdown file, if any. Recording the recent
    /// file happens here so every entry point (sidebar, keyboard, links,
    /// history) stays consistent without extra bookkeeping.
    @Published var selectedFile: FileNode? {
        didSet {
            guard let url = selectedFile?.url else { return }
            RecentFilesStore.shared.recordOpen(url)
            recentFiles = RecentFilesStore.shared.recentURLs()
        }
    }

    /// Folders currently expanded in the sidebar (by URL).
    @Published var expandedURLs: Set<URL> = []

    /// The root node when a folder is open.
    @Published private(set) var rootNode: FileNode?

    /// Most-recent folders for the welcome screen / menu.
    @Published var recentFolders: [URL] = []

    /// Most-recent documents for the welcome screen / menu.
    @Published var recentFiles: [URL] = []

    /// Bumped when the open document should be re-read (⌘R, or the file was
    /// touched on disk). `ReaderView` passes it into the WebView load key.
    @Published private(set) var refreshToken = 0

    /// Heading outline of the current document (fetched after page load).
    @Published var outline: [OutlineItem] = []

    /// Visibility of the find bar and the article TOC column (left of the
    /// reader, mirroring mad-for-web's reader layout). The TOC preference
    /// persists across launches; the column only appears when the document
    /// actually has an outline (`ContentView.showsOutlineColumn`).
    @Published var isFindVisible = false
    @Published var isOutlineVisible: Bool = UserDefaults.standard.object(forKey: "MR.tocVisible") as? Bool ?? true {
        didSet { UserDefaults.standard.set(isOutlineVisible, forKey: "MR.tocVisible") }
    }

    /// Heading id currently at the top of the viewport (scroll spy reported
    /// by the rendered page); nil above the first heading.
    @Published var activeOutlineID: String?

    /// Reader typography preferences; any change reloads the open page so the
    /// injected CSS takes effect (the reading position is preserved).
    @Published var appearance: ReaderAppearance = ReaderAppearance.load() {
        didSet {
            appearance.save()
            refreshToken += 1
        }
    }

    /// ⌘P quick-open palette state and the folder-wide markdown index.
    @Published var isQuickOpenVisible = false
    @Published private(set) var quickOpenEntries: [QuickOpenEntry] = []
    @Published private(set) var isQuickOpenIndexing = false
    private var quickOpenRoot: URL?

    /// Sidebar filename filter; empty means tree mode.
    @Published var sidebarFilter = ""

    /// Back/forward history as (folder, file) pairs. `isTimeTraveling`
    /// suppresses recording while a history entry is re-applied.
    private struct NavLocation: Equatable {
        let folder: URL
        let file: FileNode?
    }
    private var backStack: [NavLocation] = []
    private var forwardStack: [NavLocation] = []
    private var isTimeTraveling = false
    @Published private(set) var canGoBack = false
    @Published private(set) var canGoForward = false

    /// Set true right after opening a root so the first load auto-selects a file.
    private var pendingAutoSelect = false

    /// Folder loads currently in flight — dedupes the multiple triggers
    /// (toggle, sidebar onChange, row onAppear) for the same folder.
    private var loadingURLs: Set<URL> = []

    /// Recursive watcher on the open folder (debounced FSEvents).
    private lazy var watcher = FolderWatcher { [weak self] paths in
        self?.handleFilesystemEvents(paths)
    }

    /// Folder whose security-scoped access is currently held (sandbox).
    private var accessedURL: URL?

    private init() {
        recentFolders = Self.existingRecentFolders()
        recentFiles = RecentFilesStore.shared.recentURLs()
        let store = BookmarkStore.shared
        if let data = store.lastFolderData(),
           let url = store.resolve(data),
           FileManager.default.fileExists(atPath: url.path) {
            beginScopeAccess(to: url)
            rootFolder = url
            openRoot(url)
        }
    }

    /// Resolve recents and drop entries that no longer exist on disk (deleted
    /// folders, unmounted volumes) — never offer dead targets on the welcome
    /// screen, and never launch-restore into an empty tree.
    private static func existingRecentFolders() -> [URL] {
        let store = BookmarkStore.shared
        return store.recentDatas()
            .compactMap { store.resolve($0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Hold security-scoped access for the whole session the folder is open.
    /// No-op outside the sandbox; safe to call repeatedly for the same URL.
    private func beginScopeAccess(to url: URL) {
        if accessedURL != url {
            accessedURL?.stopAccessingSecurityScopedResource()
            accessedURL = nil
        }
        _ = url.startAccessingSecurityScopedResource()
        accessedURL = url
    }

    /// Open a folder from disk (⌘O, drag-drop, recents, in-document links).
    /// Re-opening the current folder is a no-op (the tree is already live).
    func open(_ url: URL) {
        guard url != rootFolder else { return }
        recordHistoryBeforeNavigation()
        BookmarkStore.shared.recordOpen(url)
        recentFolders = Self.existingRecentFolders()
        beginScopeAccess(to: url)
        rootFolder = url
        openRoot(url)
    }

    private func openRoot(_ url: URL?) {
        quickOpenEntries = []
        quickOpenRoot = nil
        sidebarFilter = ""
        MarkdownPathIndex.shared.invalidate()
        guard let url else {
            watcher.stop()
            accessedURL?.stopAccessingSecurityScopedResource()
            accessedURL = nil
            rootNode = nil
            flatNodes = []
            selectedFile = nil
            expandedURLs = []
            pendingAutoSelect = false
            return
        }
        // Persistence (bookmark + recents) is handled by `open()`; `openRoot`
        // only applies the folder to the live tree.

        let root = FileNode(url: url, kind: .folder)
        rootNode = root
        // Expand the root by default so its contents are visible immediately.
        expandedURLs = [root.url]
        // Mark that the first successful load should auto-select a markdown file.
        pendingAutoSelect = true
        // Track the folder so tree and document refresh on external changes.
        watcher.start(url: url)
        // Warm the wikilink path index so the first `[[link]]` document does
        // not pay the folder scan before it renders.
        DispatchQueue.global(qos: .utility).async { _ = MarkdownPathIndex.shared.snapshot(for: url) }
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

    /// ⌘R: re-enumerate every loaded folder and re-read the open document.
    func refresh() {
        guard rootNode != nil else { return }
        reloadLoadedFolders()
        quickOpenRoot = nil  // rebuilt lazily on the next ⌘P
        MarkdownPathIndex.shared.invalidate()  // wikilink targets may have moved
        refreshToken += 1
    }

    /// Debounced FSEvents callback: refresh the tree; re-read the open
    /// document only when the batch actually touched its file (so unrelated
    /// writes elsewhere in the repo don't reset the reader scroll position).
    func handleFilesystemEvents(_ paths: [String]) {
        guard rootNode != nil else { return }
        reloadLoadedFolders()
        if let selected = selectedFile, paths.contains(selected.url.path) {
            refreshToken += 1
        }
    }

    /// Force-reload children of every folder that has been loaded so far
    /// (expansion and selection survive — nodes are reused in place).
    private func reloadLoadedFolders() {
        guard let root = rootNode else { return }
        var stack = [root]
        while let node = stack.popLast() {
            if node.isLoaded {
                loadChildren(of: node, force: true)
                stack.append(contentsOf: (node.children ?? []).filter(\.isFolder))
            }
        }
        rebuildFlat()
    }

    /// Select a file from the sidebar or keyboard; records history + recents.
    func select(_ node: FileNode) {
        guard node.url != selectedFile?.url else { return }
        recordHistoryBeforeNavigation()
        selectedFile = node
    }

    /// Open (or jump to) a markdown file, possibly in another folder —
    /// in-document links, dropped files, external opens, recent files.
    func openFile(_ url: URL) {
        guard FileNode.kind(of: url) == .markdown else { return }
        navigate(toFolder: url.deletingLastPathComponent(),
                 file: FileNode(url: url))
    }

    /// Navigate to `file` inside `folder`, recording one history entry.
    /// Auto-select is suppressed so the explicit target always wins.
    func navigate(toFolder folder: URL, file: FileNode) {
        guard folder != rootFolder || file.url != selectedFile?.url else { return }
        recordHistoryBeforeNavigation()
        if folder != rootFolder {
            BookmarkStore.shared.recordOpen(folder)
            recentFolders = Self.existingRecentFolders()
            beginScopeAccess(to: folder)
            rootFolder = folder
            openRoot(folder)
        }
        pendingAutoSelect = false
        selectedFile = file
    }

    // MARK: - Back / forward history

    func goBack() {
        guard let target = backStack.popLast() else { return }
        if let current = currentLocation { forwardStack.append(current) }
        restoreLocation(target)
        updateHistoryFlags()
    }

    func goForward() {
        guard let target = forwardStack.popLast() else { return }
        if let current = currentLocation { backStack.append(current) }
        restoreLocation(target)
        updateHistoryFlags()
    }

    private var currentLocation: NavLocation? {
        rootFolder.map { NavLocation(folder: $0, file: selectedFile) }
    }

    private func recordHistoryBeforeNavigation() {
        guard !isTimeTraveling, let current = currentLocation else { return }
        if backStack.last != current {
            backStack.append(current)
            if backStack.count > 50 { backStack.removeFirst() }
        }
        forwardStack.removeAll()
        updateHistoryFlags()
    }

    private func restoreLocation(_ loc: NavLocation) {
        isTimeTraveling = true
        defer { isTimeTraveling = false }
        if loc.folder != rootFolder {
            beginScopeAccess(to: loc.folder)
            rootFolder = loc.folder
            openRoot(loc.folder)
        }
        pendingAutoSelect = false
        selectedFile = loc.file
    }

    private func updateHistoryFlags() {
        canGoBack = !backStack.isEmpty
        canGoForward = !forwardStack.isEmpty
    }

    // MARK: - Quick open (⌘P)

    func toggleQuickOpen() {
        guard rootFolder != nil else { return }
        if isQuickOpenVisible {
            isQuickOpenVisible = false
            return
        }
        isQuickOpenVisible = true
        ensureQuickOpenIndex()
    }

    func closeQuickOpen() {
        isQuickOpenVisible = false
    }

    func openQuickOpen(_ entry: QuickOpenEntry) {
        isQuickOpenVisible = false
        // Quick open picks a document inside the CURRENT folder — don't
        // re-root the sidebar to the file's parent like an external open.
        if isInsideRoot(entry.url) {
            select(FileNode(url: entry.url))
        } else {
            openFile(entry.url)
        }
    }

    /// Path-containment check that resolves symlinks (`/tmp` → `/private/tmp`)
    /// and standardizes both sides before comparing.
    private func isInsideRoot(_ url: URL) -> Bool {
        guard let root = rootFolder else { return false }
        let rootPath = root.standardizedFileURL.resolvingSymlinksInPath().path + "/"
        let path = url.standardizedFileURL.resolvingSymlinksInPath().path
        return path.hasPrefix(rootPath)
    }

    /// Build the folder-wide markdown index in the background (once per root;
    /// rebuilt after ⌘R or a tree refresh).
    func ensureQuickOpenIndex() {
        guard let root = rootFolder, quickOpenRoot != root, !isQuickOpenIndexing else {
            return
        }
        isQuickOpenIndexing = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let entries = QuickOpenIndex.build(root: root)
            DispatchQueue.main.async {
                guard let self else { return }
                self.isQuickOpenIndexing = false
                guard self.rootFolder == root else { return }
                self.quickOpenEntries = entries
                self.quickOpenRoot = root
            }
        }
    }

    /// Background-load children, then refresh ordering on the main thread.
    /// On the first load after opening a root, auto-select the first markdown file.
    /// `force` re-enumerates already-loaded folders (disk-change refresh).
    func loadChildren(of node: FileNode, force: Bool = false) {
        guard force || !node.isLoaded, !loadingURLs.contains(node.url) else { return }
        loadingURLs.insert(node.url)
        let url = node.url
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let kids = FileTreeLoader.loadChildren(of: url)
            DispatchQueue.main.async {
                guard let self else { return }
                self.loadingURLs.remove(url)
                // A folder switch may have created a new node for the same URL
                // while this load was in flight — deliver to the live one.
                let target: FileNode
                if let root = self.rootNode, node !== root, node.url == root.url {
                    target = root
                } else {
                    target = node
                }
                target.children = kids
                // Collapsed while loading: children are cached; the next
                // expand re-renders them, so no rebuild is needed now.
                guard self.expandedURLs.contains(target.url) else { return }
                self.rebuildFlat()
                if target === self.rootNode, self.pendingAutoSelect {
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
        flatNodes = TreeNavigation.flattenVisible(root: root, expanded: expandedURLs)
    }

    private func selectFirstMarkdown() {
        if let node = TreeNavigation.preferredEntry(in: flatNodes) {
            selectedFile = node
        }
    }

    /// Move selection by `delta` among visible markdown files.
    func moveSelection(by delta: Int) {
        let md = flatNodes.filter { $0.kind == .markdown }
        guard let idx = TreeNavigation.advance(
            index: selectedFile.flatMap { md.firstIndex(of: $0) },
            count: md.count, delta: delta) else { return }
        select(md[idx])
    }
}
