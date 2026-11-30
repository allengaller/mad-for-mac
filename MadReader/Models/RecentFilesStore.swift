import Foundation

/// Persists recently opened documents (paths — the app is unsandboxed and for
/// local use, so bookmarks buy nothing here). Missing files are filtered on
/// read, so the welcome screen never offers dead targets.
final class RecentFilesStore {
    static let shared = RecentFilesStore()

    private let defaults: UserDefaults
    private let key = "MR.recentFiles"
    private let maxCount = 8

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Most-recent first, existing files only.
    func recentURLs() -> [URL] {
        (defaults.stringArray(forKey: key) ?? [])
            .map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    func recordOpen(_ url: URL) {
        let path = url.standardizedFileURL.path
        var list = defaults.stringArray(forKey: key) ?? []
        list.removeAll { $0 == path }
        list.insert(path, at: 0)
        if list.count > maxCount { list = Array(list.prefix(maxCount)) }
        defaults.set(list, forKey: key)
    }
}