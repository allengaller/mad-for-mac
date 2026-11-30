import SwiftUI

@main
struct MadReaderApp: App {
    // Single shared state across the whole app — no per-window copies.
    @StateObject private var state = AppState.shared

    var body: some Scene {
        // `handlesExternalEvents(matching: ["*"])` makes macOS route external
        // open events (Dock/Finder "open with", `onOpenURL`) into the EXISTING
        // window instead of spawning a new one → fixes the multi-window bug.
        WindowGroup {
            ContentView()
                .environmentObject(state)
                .frame(minWidth: 860, minHeight: 460)
                .handlesExternalEvents(preferring: ["main"], allowing: ["main"])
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
        }
        CommandGroup(after: .textEditing) {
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
            // A single .md: open its folder and select the file.
            state.open(url.deletingLastPathComponent())
            state.selectExplicitly(FileNode(url: url))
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
