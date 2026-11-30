import Foundation

/// Remembers the scroll offset of each document (keyed by file path), so
/// switching files or relaunching returns to where reading stopped.
///
/// Main-thread only: the reader reports and reads positions on the main queue.
/// Entries carry a timestamp so the store can prune the least recently seen
/// documents and keep UserDefaults bounded.
final class ReadingPositionStore {
    static let shared = ReadingPositionStore()

    private struct Entry: Codable {
        var y: Double
        var seen: TimeInterval
    }

    private let defaults: UserDefaults
    private let key = "MR.readPositions"
    private let maxEntries = 200
    private var cache: [String: Entry]?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func position(for url: URL) -> Double {
        entries()[url.standardizedFileURL.path]?.y ?? 0
    }

    func save(_ y: Double, for url: URL) {
        guard y.isFinite, y >= 0 else { return }
        var all = entries()
        all[url.standardizedFileURL.path] =
            Entry(y: y, seen: Date().timeIntervalSince1970)
        if all.count > maxEntries {
            let keep = all.sorted { $0.value.seen > $1.value.seen }.prefix(maxEntries)
            all = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
        }
        cache = all
        if let data = try? JSONEncoder().encode(all) {
            defaults.set(data, forKey: key)
        }
    }

    private func entries() -> [String: Entry] {
        if let cache { return cache }
        let loaded: [String: Entry]
        if let data = defaults.data(forKey: key),
           let decoded = try? JSONDecoder().decode([String: Entry].self, from: data) {
            loaded = decoded
        } else {
            loaded = [:]
        }
        cache = loaded
        return loaded
    }
}