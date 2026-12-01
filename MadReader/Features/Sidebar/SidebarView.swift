import SwiftUI

/// The file tree sidebar. The root folder is shown as a top-level disclosure
/// group; subfolders nest recursively and load their children lazily. A
/// filename filter at the top switches the list into flat results mode over
/// the currently loaded tree.
struct SidebarView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "line.3.horizontal.decrease.circle")
                    .foregroundStyle(.secondary)
                TextField("过滤文件…", text: $state.sidebarFilter)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                if !state.sidebarFilter.isEmpty {
                    Button {
                        state.sidebarFilter = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)

            Divider()

            // Selection goes through AppState.select so history and recents
            // are recorded; a plain $selectedFile binding would bypass both.
            List(selection: Binding<FileNode?>(
                get: { state.selectedFile },
                set: { if let node = $0 { state.select(node) } }
            )) {
                if let root = state.rootNode {
                    if state.sidebarFilter.trimmingCharacters(in: .whitespaces).isEmpty {
                        NodeRow(node: root, isRoot: true, depth: 0)
                    } else {
                        filterResults(root)
                    }
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .listRowSeparator(.hidden)
                }
            }
            .listStyle(.sidebar)
        }
    }

    @ViewBuilder
    private func filterResults(_ root: FileNode) -> some View {
        let matches = TreeNavigation.loadedMarkdownFiles(root: root,
                                                         matching: state.sidebarFilter)
        if matches.isEmpty {
            Text("无匹配文件")
                .foregroundStyle(.secondary)
                .listRowSeparator(.hidden)
        } else {
            ForEach(matches, id: \.url) { node in
                Label {
                    Text(node.name).lineLimit(1)
                } icon: {
                    Image(systemName: "doc.text")
                        .foregroundStyle(.secondary)
                }
                .font(.system(size: 13))
                .tag(node)
                .listRowSeparator(.hidden)
                .help(node.url.path)
            }
        }
    }
}

/// One row in the tree. Observes its node so async child loads re-render it.
///
/// Expansion state is held locally (`@State`) and seeded from the global
/// `AppState.expandedURLs`. This breaks a re-entrancy cycle that occurred when
/// the DisclosureGroup binding read+wrote the `@Published` set directly.
struct NodeRow: View {
    @ObservedObject var node: FileNode
    let isRoot: Bool
    let depth: Int
    @EnvironmentObject private var state: AppState
    @State private var expanded: Bool

    init(node: FileNode, isRoot: Bool, depth: Int) {
        self.node = node
        self.isRoot = isRoot
        self.depth = depth
        // Seed from global state at creation time.
        _expanded = State(initialValue: AppState.shared.expandedURLs.contains(node.url))
    }

    var body: some View {
        if node.isFolder {
            DisclosureGroup(isExpanded: $expanded) {
                if let kids = node.children {
                    ForEach(kids, id: \.url) { kid in
                        NodeRow(node: kid, isRoot: false, depth: depth + 1)
                    }
                } else {
                    ProgressView().controlSize(.small)
                        .padding(.leading, CGFloat(depth + 1) * 12)
                        .listRowSeparator(.hidden)
                        // Re-opening the same folder recreates FileNodes but
                        // reuses rows (identity = URL), so onChange(of: expanded)
                        // never fires again — load on first appearance too.
                        .onAppear {
                            if !node.isLoaded { state.loadChildren(of: node) }
                        }
                }
            } label: {
                Label {
                    Text(isRoot ? (state.rootFolder?.lastPathComponent ?? node.name) : node.name)
                        .lineLimit(1)
                } icon: {
                    Image(systemName: expanded ? "folder.fill" : "folder")
                        .foregroundStyle(.secondary)
                }
                .font(.system(size: 13, weight: isRoot ? .semibold : .regular))
            }
            .listRowSeparator(.hidden)
            .onChange(of: expanded) { _, newState in
                if newState {
                    state.expandedURLs.insert(node.url)
                    if !node.isLoaded { state.loadChildren(of: node) }
                } else {
                    state.expandedURLs.remove(node.url)
                }
                state.rebuildFlat()
            }
        } else {
            Label {
                Text(node.name).lineLimit(1)
            } icon: {
                Image(systemName: "doc.text")
                    .foregroundStyle(.secondary)
            }
            .font(.system(size: 13))
            .tag(node)   // only files participate in selection
            .listRowSeparator(.hidden)
        }
    }
}