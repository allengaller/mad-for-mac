import Foundation

/// Persists the last-opened folder (and a short recent list) in UserDefaults.
///
/// We are not sandboxed (direct distribution), so persisting the path string
/// is sufficient — no security-scoped bookmarks required.
final class BookmarkStore {
    static let shared = BookmarkStore()

    private let defaults = UserDefaults.standard
    private let lastKey = "MR.lastFolder"
    private let recentKey = "MR.recentFolders"
    private let maxRecent = 8

    private init() {}

    /// The folder to restore on launch, if it still exists.
    var lastFolder: URL? {
        get {
            guard let path = defaults.string(forKey: lastKey) else { return nil }
            let url = URL(fileURLWithPath: path)
            return FileManager.default.fileExists(atPath: url.path) ? url : nil
        }
        set {
            if let url = newValue {
                defaults.set(url.path, forKey: lastKey)
                addRecent(url)
            } else {
                defaults.removeObject(forKey: lastKey)
            }
        }
    }

    /// Recently opened folders, most-recent first, deduped.
    var recentFolders: [URL] {
        let paths = (defaults.array(forKey: recentKey) as? [String]) ?? []
        return paths
            .map(URL.init(fileURLWithPath:))
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    private func addRecent(_ url: URL) {
        var list = recentFolders.filter { $0.path != url.path }
        list.insert(url, at: 0)
        if list.count > maxRecent { list = Array(list.prefix(maxRecent)) }
        defaults.set(list.map(\.path), forKey: recentKey)
    }
}
