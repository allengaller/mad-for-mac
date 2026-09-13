import Foundation
import Combine

/// A node in the directory tree shown in the sidebar.
///
/// `ObservableObject` so that when `children` is populated (asynchronously),
/// any SwiftUI view observing the node re-renders automatically — no manual
/// refresh needed. Equality/hashing are based solely on `url`.
final class FileNode: ObservableObject, Hashable, Identifiable, @unchecked Sendable {
    enum Kind: String { case folder, markdown, other }

    let url: URL
    let name: String
    let kind: Kind

    /// Lazily-populated children for folders. `nil` until first loaded.
    /// Mutated on the main thread; the `objectWillChange` publisher fires so
    /// observing views refresh.
    @Published var children: [FileNode]?

    var isLoaded: Bool { children != nil }
    var isFolder: Bool { kind == .folder }

    var id: URL { url }

    init(url: URL, name: String? = nil, kind: Kind? = nil) {
        self.url = url
        self.name = name ?? (try? url.resourceValues(forKeys: [.localizedNameKey]).localizedName) ?? url.lastPathComponent
        self.kind = kind ?? FileNode.kind(of: url)
    }

    /// Cheap classification from the URL extension; avoids `stat` for unknowns.
    static func kind(of url: URL) -> Kind {
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
            return .folder
        }
        return isMarkdownPath(url) ? .markdown : .other
    }

    /// Markdown test by extension alone (no filesystem access).
    static func isMarkdownPath(_ url: URL) -> Bool {
        switch url.pathExtension.lowercased() {
        case "md", "markdown", "mdown", "mkd": return true
        default: return false
        }
    }

    static func == (lhs: FileNode, rhs: FileNode) -> Bool { lhs.url == rhs.url }
    func hash(into hasher: inout Hasher) { hasher.combine(url) }
}
