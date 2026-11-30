import SwiftUI

@main
struct MadReaderApp: App {
    // Single shared state across the whole app — no per-window copies.
    @StateObject private var state = AppState.shared

    var body: some Scene {
        // Single-window app by design: `Window` guarantees exactly one scene,
        // so external open events can never spawn duplicates that would fight
        // over the shared WKWebView.
        Window("MadReader", id: "main") {
            ContentView()
                .environmentObject(state)
                .frame(minWidth: 860, minHeight: 460)
                .onOpenURL { url in handleOpen(url) }
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified(showsTitle: true))
        .commands { commandGroup }
    }

    @CommandsBuilder
    private var commandGroup: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("打开目录…") { openFolder() }
                .keyboardShortcut("o", modifiers: .command)
        }
        CommandGroup(after: .newItem) {
            Menu("最近打开") {
                if state.recentFolders.isEmpty {
                    Text("无").foregroundStyle(.secondary)
                } else {
                    ForEach(state.recentFolders, id: \.self) { url in
                        Button(url.lastPathComponent) { state.open(url) }
                    }
                }
            }
            Menu("最近文件") {
                if state.recentFiles.isEmpty {
                    Text("无").foregroundStyle(.secondary)
                } else {
                    ForEach(state.recentFiles, id: \.self) { url in
                        Button(url.lastPathComponent) { state.openFile(url) }
                    }
                }
            }
        }
        CommandGroup(after: .textEditing) {
            Button("后退") { state.goBack() }
                .keyboardShortcut("[", modifiers: .command)
                .disabled(!state.canGoBack)
            Button("前进") { state.goForward() }
                .keyboardShortcut("]", modifiers: .command)
                .disabled(!state.canGoForward)
            Divider()
            Button("查找…") {
                if state.selectedFile != nil { state.isFindVisible = true }
            }
            .keyboardShortcut("f", modifiers: .command)
            Button("刷新") { state.refresh() }
                .keyboardShortcut("r", modifiers: .command)
            Button("目录") { state.isOutlineVisible.toggle() }
                .keyboardShortcut("t", modifiers: [.command, .shift])
            Divider()
            Button("上一个文件") { state.moveSelection(by: -1) }
                .keyboardShortcut(.upArrow, modifiers: [])
            Button("下一个文件") { state.moveSelection(by: 1) }
                .keyboardShortcut(.downArrow, modifiers: [])
        }
        CommandGroup(after: .sidebar) {
            Button("放大") { ReaderCoordinator.shared.zoomIn() }
                .keyboardShortcut("=", modifiers: .command)
            Button("缩小") { ReaderCoordinator.shared.zoomOut() }
                .keyboardShortcut("-", modifiers: .command)
            Button("实际大小") { ReaderCoordinator.shared.resetZoom() }
                .keyboardShortcut("0", modifiers: .command)
        }
    }

    /// Route an external "open" event: open the folder/file in the shared state.
    private func handleOpen(_ url: URL) {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { return }
        if isDir.boolValue {
            state.open(url)
        } else if FileNode.kind(of: url) == .markdown {
            // A single .md: open its folder and select the file (records
            // history + recents through the shared navigation entry point).
            state.openFile(url)
        }
        bringToFront()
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

    /// Make sure the (single) window comes to the front on an external open.
    private func bringToFront() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.windows.first?.makeKeyAndOrderFront(nil)
    }
}
