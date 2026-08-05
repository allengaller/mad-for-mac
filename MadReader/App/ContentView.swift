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
    }

    @ViewBuilder
    private func readerLayout(_ root: URL) -> some View {
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 200, ideal: 260, max: 440)
        } detail: {
            ReaderView()
        }
        .navigationSubtitle(root.lastPathComponent)
    }
}
