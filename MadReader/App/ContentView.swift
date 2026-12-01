import SwiftUI

/// Root layout: welcome screen when no folder is open, otherwise the
/// sidebar + article TOC + reader layout.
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
        .overlay(alignment: .top) {
            if state.isQuickOpenVisible {
                QuickOpenPanel()
                    .padding(.top, 10)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.12), value: state.isQuickOpenVisible)
    }

    @ViewBuilder
    private func readerLayout(_ root: URL) -> some View {
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 200, ideal: 260, max: 440)
        } detail: {
            // Sidebar | TOC | Reader — the TOC sits immediately left of the
            // article, matching mad-for-web's reader layout. Below two
            // headings it collapses away (like the web's toc-empty rule).
            HStack(spacing: 0) {
                if showsOutlineColumn {
                    OutlinePanel()
                        .frame(width: 210)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                    Divider()
                }
                ReaderView()
            }
            .animation(.easeOut(duration: 0.15), value: showsOutlineColumn)
        }
        .navigationTitle(state.selectedFile?.name ?? "")
        .navigationSubtitle(root.lastPathComponent)
    }

    private var showsOutlineColumn: Bool {
        state.isOutlineVisible && state.selectedFile != nil && state.outline.count > 1
    }
}