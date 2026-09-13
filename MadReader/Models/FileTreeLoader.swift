import Foundation

/// Loads directory contents on a background queue, lazily per folder.
///
/// Designed for speed on large trees: only immediate children are enumerated
/// per call, hidden/ignored directories are skipped, and results are sorted
/// (folders first, then alphabetical). Non-`.md` files are filtered out so
/// the sidebar stays focused. Directory flags come from the resource values
/// prefetched during enumeration — no per-entry `stat` syscalls.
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
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants]
        ) else { return [] }

        var nodes: [FileNode] = []
        nodes.reserveCapacity(raw.count)
        for entry in raw {
            let name = entry.lastPathComponent
            if shouldSkip(name) { continue }

            // Directory flag from the prefetched values; fall back to one
            // stat only if the value is unavailable (broken symlinks etc.).
            var isDir = (try? entry.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory
            if isDir == nil {
                var flag: ObjCBool = false
                isDir = FileManager.default.fileExists(atPath: entry.path, isDirectory: &flag)
                    ? flag.boolValue : false
            }

            // Keep folders always; keep only markdown files.
            guard let kind: FileNode.Kind = (isDir ?? false)
                ? .folder
                : (FileNode.isMarkdownPath(entry) ? .markdown : nil)
            else { continue }
            nodes.append(FileNode(url: entry, name: name, kind: kind))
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
