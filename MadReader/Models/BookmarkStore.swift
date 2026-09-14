import Foundation

/// Persists the last-opened folder and the recents list as **security-scoped
/// bookmarks**, so restore-on-launch and recents keep working inside the
/// App Store sandbox.
///
/// Same binary runs fine unsandboxed (direct distribution): the
/// `.withSecurityScope` flag is simply inert there. On first launch the
/// legacy path-string keys are migrated to bookmarks, best effort.
final class BookmarkStore {
    static let shared = BookmarkStore()

    private let defaults = UserDefaults.standard
    private let lastKey = "MR.lastFolderBM"
    private let recentKey = "MR.recentBM"
    private let legacyLastKey = "MR.lastFolder"
    private let legacyRecentKey = "MR.recentFolders"
    private let maxRecent = 8

    private init() {}

    // MARK: - Bookmark primitives

    /// Resolve bookmark data to a URL. Returns nil if stale/broken.
    func resolve(_ data: Data) -> URL? {
        var stale = false
        return try? URL(resolvingBookmarkData: data,
                        options: .withSecurityScope,
                        relativeTo: nil,
                        bookmarkDataIsStale: &stale)
    }

    /// Create security-scoped bookmark data for a URL (nil if inaccessible).
    func makeBookmark(for url: URL) -> Data? {
        try? url.bookmarkData(options: .withSecurityScope,
                              includingResourceValuesForKeys: nil,
                              relativeTo: nil)
    }

    // MARK: - Last folder

    /// Bookmark data for the folder to restore on launch.
    func lastFolderData() -> Data? {
        if let data = defaults.data(forKey: lastKey) { return data }
        return migrateLegacyLast()
    }

    private func migrateLegacyLast() -> Data? {
        guard let path = defaults.string(forKey: legacyLastKey),
              FileManager.default.fileExists(atPath: path) else { return nil }
        let url = URL(fileURLWithPath: path)
        guard let data = makeBookmark(for: url) else { return nil }
        defaults.set(data, forKey: lastKey)
        return data
    }

    // MARK: - Recents

    /// Bookmark data for each recent folder, most-recent first.
    func recentDatas() -> [Data] {
        if let list = defaults.array(forKey: recentKey) as? [Data], !list.isEmpty {
            return list
        }
        return migrateLegacyRecents()
    }

    private func migrateLegacyRecents() -> [Data] {
        let paths = (defaults.array(forKey: legacyRecentKey) as? [String]) ?? []
        let list = paths.compactMap { path -> Data? in
            guard FileManager.default.fileExists(atPath: path) else { return nil }
            return makeBookmark(for: URL(fileURLWithPath: path))
        }
        if !list.isEmpty { defaults.set(list, forKey: recentKey) }
        return list
    }

    /// Record an opened folder: becomes "last" and moves to the top of recents.
    func recordOpen(_ url: URL) {
        guard let data = makeBookmark(for: url) else { return }
        defaults.set(data, forKey: lastKey)

        var list = recentDatas().filter {
            resolve($0)?.standardizedFileURL != url.standardizedFileURL
        }
        list.insert(data, at: 0)
        if list.count > maxRecent { list = Array(list.prefix(maxRecent)) }
        defaults.set(list, forKey: recentKey)
    }
}
