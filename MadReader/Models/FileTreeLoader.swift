import Foundation

/// Loads directory contents on a background queue, lazily per folder.
///
/// Designed for speed on large trees: only immediate children are enumerated
/// per call, hidden/ignored directories are skipped, and results are sorted
/// (folders first, then alphabetical). Non-`.md` files are filtered out so
/// the sidebar stays focused.
final class FileTreeLoader {
    /// Directory names that are never traversed (VCS, build output, etc.).
    static let ignoredDirs: Set<String> = [
        ".git", ".svn", ".hg", ".DS_Store", "node_modules", ".build",
        "DerivedData", "build", ".swiftpm", ".Trash",
    ]

    /// Directories to skip entirely when scanning (common dev/junk folders).
    static func shouldSkip(_ name: String) -> Bool { ignoredDirs.contains(name) || name.hasPrefix(".") }

    /// Enumerate immediate children of `url`. Called off the main thread.
    static func loadChildren(of url: URL) -> [FileNode] {
        guard let raw = try? FileManager.default.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: [.isDirectoryKey, .localizedNameKey],
            options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants]
        ) else { return [] }

        var nodes: [FileNode] = []
        nodes.reserveCapacity(raw.count)
        for entry in raw {
            let name = entry.lastPathComponent
            if shouldSkip(name) { continue }

            // Resolve directory flag from the fetched resource values (one stat pass).
            var isDir: ObjCBool = false
            FileManager.default.fileExists(atPath: entry.path, isDirectory: &isDir)
            let kind: FileNode.Kind = isDir.boolValue ? .folder : FileNode.kind(of: entry)

            // Keep folders always; keep only markdown files.
            if kind == .other { continue }
            nodes.append(FileNode(url: entry, kind: kind))
        }

        // Folders first, then files; both alphabetical, case-insensitive.
        nodes.sort { lhs, rhs in
            (lhs.kind == .folder, lhs.name.lowercased()) <
                (rhs.kind == .folder, rhs.name.lowercased())
        }
        return nodes
    }
}

private func < <T: Comparable>(lhs: (Bool, T), rhs: (Bool, T)) -> Bool {
    if lhs.0 != rhs.0 { return lhs.0 && !rhs.0 }
    return lhs.1 < rhs.1
}
