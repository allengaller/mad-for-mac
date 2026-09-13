import SwiftUI
import WebKit

/// Renders the selected Markdown file in a reusable WKWebView.
/// The WebView instance is reused across file switches (only `loadHTMLString`
/// is re-issued), avoiding view-rebuild cost.
struct ReaderView: View {
    @EnvironmentObject private var state: AppState
    private var coordinator: ReaderCoordinator { .shared }

    var body: some View {
        Group {
            if let file = state.selectedFile {
                WebViewHost(coordinator: coordinator, file: file, refresh: state.refreshToken)
                    .onChange(of: file.id) { _, _ in
                        // The new page starts clean; stale marks/counters would
                        // only confuse — reset the find bar too.
                        state.isFindVisible = false
                    }
            } else {
                emptyState
            }
        }
        .background(Color(nsColor: .textBackgroundColor))
        // Floating find HUD (top-trailing), like TextEdit/Safari — never a
        // full-width strip that fights the toolbar's rounded corners.
        .overlay(alignment: .topTrailing) {
            if state.isFindVisible, state.selectedFile != nil {
                FindBar(coordinator: coordinator)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.15), value: state.isFindVisible)
        .toolbar {
            ToolbarItem {
                Button {
                    state.isOutlineVisible.toggle()
                } label: {
                    Image(systemName: "list.bullet.indent")
                }
                .help("大纲（⇧⌘T）")
            }
        }
        .onAppear {
            // AppState is a process-lifetime singleton; a strong capture here
            // lives exactly as long as the coordinator itself.
            coordinator.onOutline = { items in state.outline = items }
        }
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
    /// Single-window app: one shared coordinator, reachable from the scene
    /// level (inspector) and the reader view alike.
    static let shared = ReaderCoordinator()

    private let navigationDelegate = ReaderNavigationDelegate()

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

    /// Document currently requested. `updateNSView` runs on every SwiftUI
    /// re-render (e.g. sidebar expansion toggles); without this guard each of
    /// those re-issued `loadHTMLString`, resetting scroll and flickering.
    private var requestedURL: URL?

    /// Refresh token the current request was issued for (⌘R / disk changes).
    private var requestedRefresh = 0

    /// Bumped per request; stale background completions (user arrowed through
    /// files faster than disk reads) are dropped instead of winning the race.
    private var requestGeneration = 0

    /// Called on the main thread after each document finished loading, with
    /// the heading outline extracted from the page.
    var onOutline: (([OutlineItem]) -> Void)?

    init() {
        webView.navigationDelegate = navigationDelegate
        navigationDelegate.onLoaded = { [weak self] in self?.emitOutline() }
    }

    /// Registers a load request and returns its generation token, or nil when
    /// `url` (+ refresh token) is already the document on screen.
    func requestLoadIfNeeded(for url: URL, refresh: Int) -> Int? {
        guard requestedURL != url || requestedRefresh != refresh else { return nil }
        requestedURL = url
        requestedRefresh = refresh
        requestGeneration += 1
        return requestGeneration
    }

    func load(_ html: String, baseURL: URL, generation: Int) {
        guard generation == requestGeneration else { return }
        webView.loadHTMLString(html, baseURL: baseURL)
    }

    private func emitOutline() {
        webView.evaluateJavaScript("JSON.stringify(window.__mrOutline || [])") { [weak self] result, _ in
            guard let self,
                  let json = result as? String,
                  let items = try? JSONDecoder().decode([OutlineItem].self, from: Data(json.utf8))
            else { return }
            self.onOutline?(items)
        }
    }
}

/// NSViewRepresentable bridge that loads HTML for the current file.
struct WebViewHost: NSViewRepresentable {
    let coordinator: ReaderCoordinator
    let file: FileNode
    let refresh: Int

    func makeNSView(context: Context) -> WKWebView { coordinator.webView }

    func updateNSView(_ webView: WKWebView, context: Context) {
        guard let generation = coordinator.requestLoadIfNeeded(for: file.url, refresh: refresh)
        else { return }

        // Read file on a background queue, then load HTML on main.
        let url = file.url
        let base = url.deletingLastPathComponent()
        DispatchQueue.global(qos: .userInitiated).async {
            let source = (try? String(contentsOf: url, encoding: .utf8)) ?? "（无法读取文件）"
            let html = MarkdownRenderer.render(source: source, baseURL: base)
            DispatchQueue.main.async {
                coordinator.load(html, baseURL: base, generation: generation)
            }
        }
    }
}

/// Keeps the reader pane stable across link clicks: external links go to the
/// default browser, .md links open in-app, and everything else (fragment
/// jumps, stray navigations) is ignored instead of replacing the rendered
/// document with a directory listing or error page.
@MainActor
private final class ReaderNavigationDelegate: NSObject, WKNavigationDelegate {
    /// Fires after the rendered page finished loading (used to fetch outline).
    var onLoaded: (() -> Void)?

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        onLoaded?()
    }

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        // Only deliberate link clicks are routed; image/css subresource loads
        // pass through so relative assets keep resolving against baseURL.
        guard navigationAction.navigationType == .linkActivated,
              let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }
        switch url.scheme {
        case "http", "https", "mailto":
            NSWorkspace.shared.open(url)
            decisionHandler(.cancel)
        case "file" where FileNode.isMarkdownPath(url):
            let file = url
            AppState.shared.open(file.deletingLastPathComponent())
            AppState.shared.selectExplicitly(FileNode(url: file))
            decisionHandler(.cancel)
        default:
            decisionHandler(.cancel)
        }
    }
}

// MARK: - Find bar

private struct FindResult: Codable {
    var count: Int
    var index: Int
}

/// Compact find overlay (⌘F): debounced live search with match marks inside
/// the WKWebView, next/prev stepping, Esc to close.
private struct FindBar: View {
    let coordinator: ReaderCoordinator
    @EnvironmentObject private var state: AppState
    @State private var query = ""
    @State private var result = FindResult(count: 0, index: -1)
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("查找", text: $query)
                .textFieldStyle(.plain)
                .focused($focused)
                .onSubmit { step(1) }
                .onExitCommand { close() }
            Text(caption)
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(minWidth: 44, alignment: .trailing)
            Button { step(-1) } label: { Image(systemName: "chevron.up") }
                .disabled(result.count == 0)
            Button { step(1) } label: { Image(systemName: "chevron.down") }
                .disabled(result.count == 0)
            Divider().frame(height: 14)
            Button { close() } label: { Image(systemName: "xmark") }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(.quaternary, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.22), radius: 9, y: 3)
        .padding(.top, 6)
        .padding(.trailing, 14)
        .task(id: query) {
            if query.isEmpty {
                evaluate("window.__mrClear && window.__mrClear()")
                result = FindResult(count: 0, index: -1)
                return
            }
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard !Task.isCancelled else { return }
            find(query)
        }
        .onAppear {
            DispatchQueue.main.async { focused = true }
        }
    }

    private var caption: String {
        if query.isEmpty { return "" }
        if result.count == 0 { return "无结果" }
        return "\(result.index + 1)/\(result.count)"
    }

    private func find(_ q: String) {
        let encoded = String(
            data: (try? JSONEncoder().encode(q)) ?? Data("".utf8), encoding: .utf8) ?? "\"\""
        evaluate("window.__mrFind(\(encoded))")
    }

    private func step(_ delta: Int) {
        evaluate("window.__mrFindStep(\(delta))")
    }

    private func close() {
        state.isFindVisible = false
        evaluate("window.__mrClear && window.__mrClear()")
    }

    private func evaluate(_ js: String) {
        coordinator.webView.evaluateJavaScript(js) { obj, _ in
            guard let s = obj as? String,
                  let data = s.data(using: .utf8),
                  let r = try? JSONDecoder().decode(FindResult.self, from: data) else { return }
            result = r
        }
    }
}
