import SwiftUI
import UniformTypeIdentifiers

/// Empty state: drop a folder here, pick one, or pick from recent.
struct WelcomeScreen: View {
    @EnvironmentObject private var state: AppState
    @State private var isTargeted = false

    var body: some View {
        VStack(spacing: 28) {
            Spacer()

            Image(systemName: "books.vertical.fill")
                .font(.system(size: 64, weight: .light))
                .foregroundStyle(.tint)
                .symbolEffect(.pulse, options: .repeating)

            VStack(spacing: 8) {
                Text("MadReader")
                    .font(.largeTitle.bold())
                Text("精简的 Markdown 阅读器")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 14) {
                Button {
                    openFolder()
                } label: {
                    Label("选择目录…", systemImage: "folder.badge.plus")
                        .padding(.horizontal, 18).padding(.vertical, 9)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Text("或把一个文件夹拖到这里")
                    .font(.callout)
                    .foregroundStyle(.tertiary)
            }

            if !state.recentFolders.isEmpty {
                recentList
            }

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(40)
        .background {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(isTargeted ? Color.accentColor : Color.clear, lineWidth: 3)
                .background(
                    RoundedRectangle(cornerRadius: 16)
                        .fill(isTargeted ? Color.accentColor.opacity(0.08) : Color.clear)
                )
                .padding(8)
        }
        .onDrop(of: [.fileURL], isTargeted: $isTargeted) { providers in
            handleDrop(providers)
        }
    }

    private var recentList: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("最近打开")
                .font(.headline)
                .foregroundStyle(.secondary)
            ForEach(state.recentFolders.prefix(5), id: \.self) { url in
                Button {
                    state.open(url)
                } label: {
                    Label {
                        Text(url.lastPathComponent).lineLimit(1)
                    } icon: {
                        Image(systemName: "clock.arrow.circlepath")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .help(url.path)
            }
        }
        .padding(.top, 8)
    }

    private func openFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "打开"
        panel.message = "选择一个包含 Markdown 文件的目录"
        if panel.runModal() == .OK, let url = panel.url {
            state.open(url)
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        provider.loadItem(forTypeIdentifier: "public.file-url", options: nil) { item, _ in
            guard let data = item as? Data,
                  let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) {
                DispatchQueue.main.async {
                    if isDir.boolValue { state.open(url) }
                    else if FileNode.kind(of: url) == .markdown {
                        state.open(url.deletingLastPathComponent())
                        state.selectedFile = FileNode(url: url)
                    }
                }
            }
        }
        return true
    }
}
