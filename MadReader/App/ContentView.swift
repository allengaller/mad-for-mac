import SwiftUI

/// Root layout: welcome screen when no folder is open, otherwise the
/// sidebar + reader split view.
struct ContentView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        Group {
            if let root = state.rootFolder {
                readerLayout(root)
            } else {
                WelcomeScreen()
            }
        }
        .onAppear {
            // No compiled AppIcon asset (actool-less builds) — brand the Dock
            // with the same vector mark the welcome screen shows.
            NSApp.applicationIconImage = MadLogo.appIconImage()
        }
    }

    @ViewBuilder
    private func readerLayout(_ root: URL) -> some View {
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 200, ideal: 260, max: 440)
        } detail: {
            ReaderView()
        }
        // Scene-level inspector: macOS treats it as a trailing column with the
        // same floating treatment as the sidebar — symmetric corners. Nesting
        // it inside the detail column clips it to that column instead.
        .inspector(isPresented: $state.isOutlineVisible) {
            OutlinePanel()
        }
        .navigationTitle(state.selectedFile?.name ?? "")
        .navigationSubtitle(root.lastPathComponent)
    }
}
