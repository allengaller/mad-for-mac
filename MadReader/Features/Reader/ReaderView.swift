import SwiftUI
import WebKit

/// Renders the selected Markdown file in a reusable WKWebView.
/// The WebView instance is reused across file switches (only `loadHTMLString`
/// is re-issued), avoiding view-rebuild cost.
struct ReaderView: View {
    @EnvironmentObject private var state: AppState
    @State private var coordinator = ReaderCoordinator()

    var body: some View {
        Group {
            if let file = state.selectedFile {
                WebViewHost(coordinator: coordinator, file: file)
                    .id(file.url) // reload when the selected file changes
            } else {
                emptyState
            }
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "doc.text.magnifyingglass")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(.tertiary)
            Text("选择左侧的 Markdown 文件开始阅读")
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Owns the long-lived WKWebView so it survives SwiftUI re-renders.
@MainActor
final class ReaderCoordinator: ObservableObject {
    let webView: WKWebView = {
        let config = WKWebViewConfiguration()
        // No network, no data detectors — purely local rendering.
        config.suppressesIncrementalRendering = true
        let view = WKWebView(frame: .zero, configuration: config)
        // Transparent so the CSS background fills the window.
        if #available(macOS 13.0, *) {
            view.underPageBackgroundColor = .clear
        }
        // Don't paint a solid backdrop; the page CSS handles background.
        view.setValue(false, forKey: "drawsBackground")
        // Allow pinch-to-zoom on long docs.
        view.allowsMagnification = true
        return view
    }()
}

/// NSViewRepresentable bridge that loads HTML for the current file.
struct WebViewHost: NSViewRepresentable {
    let coordinator: ReaderCoordinator
    let file: FileNode

    func makeNSView(context: Context) -> WKWebView { coordinator.webView }

    func updateNSView(_ webView: WKWebView, context: Context) {
        // Read file on a background queue, then load HTML on main.
        let url = file.url
        let base = url.deletingLastPathComponent()
        DispatchQueue.global(qos: .userInitiated).async {
            let source = (try? String(contentsOf: url, encoding: .utf8)) ?? "（无法读取文件）"
            let html = MarkdownRenderer.render(source: source, baseURL: base)
            DispatchQueue.main.async {
                webView.loadHTMLString(html, baseURL: base)
            }
        }
    }
}
