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
                        // The new page starts clean; stale marks, counters and
                        // the previous document's outline would only confuse.
                        state.isFindVisible = false
                        state.outline = []
                        state.activeOutlineID = nil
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
                .help("目录（⇧⌘T）")
            }
        }
        .onAppear {
            // AppState is a process-lifetime singleton; a strong capture here
            // lives exactly as long as the coordinator itself.
            coordinator.onOutline = { items in state.outline = items }
            coordinator.onActiveHeading = { id in state.activeOutlineID = id }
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
    private let activeHeadingProxy = ActiveHeadingProxy()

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

    /// Called on the main thread with the heading id at the top of the
    /// viewport (scroll spy), or nil above the first heading.
    var onActiveHeading: ((String?) -> Void)?

    /// Last issued page, replayed verbatim if the Web content process dies
    /// (WebKit recycling, memory pressure) — a dead pane recovers instead of
    /// going permanently blank.
    private var lastPage: (html: String, baseURL: URL, needsMermaid: Bool)?

    /// Page zoom driven by ⌘+/⌘-/⌘0 in the View menu. Lives on the
    /// WKWebView itself so it survives document switches.
    private(set) var pageZoom: CGFloat = 1.0

    func zoomIn() { applyZoom(pageZoom + 0.1) }
    func zoomOut() { applyZoom(pageZoom - 0.1) }
    func resetZoom() { applyZoom(1.0) }

    private func applyZoom(_ value: CGFloat) {
        let clamped = min(max(value, 0.7), 2.5)
        pageZoom = (clamped * 10).rounded() / 10
        webView.pageZoom = pageZoom
    }

    init() {
        webView.navigationDelegate = navigationDelegate
        navigationDelegate.onLoaded = { [weak self] in self?.emitOutline() }
        navigationDelegate.onProcessTerminated = { [weak self] in self?.reloadLastPage() }
        webView.configuration.userContentController.add(activeHeadingProxy, name: "mrActive")
        activeHeadingProxy.onActive = { [weak self] id in self?.onActiveHeading?(id) }
        installOfflineRules()
        // Warm the mermaid runtime off the main thread so the first document
        // with a diagram doesn't stall on a 3.4 MB bundle read.
        DispatchQueue.global(qos: .utility).async { _ = MarkdownRenderer.mermaidRuntime }
    }

    /// Throttle for crash replays (see `reloadLastPage`).
    private var lastReplayAt = Date.distantPast

    /// Re-show the last issued page after a WebKit content-process crash.
    private func reloadLastPage() {
        // A page that crashes the process deterministically must not be
        // replayed in a tight loop; one replay per 3 s at most.
        guard let page = lastPage,
              Date().timeIntervalSince(lastReplayAt) > 3 else { return }
        lastReplayAt = Date()
        setMermaidRuntimeInstalled(page.needsMermaid)
        webView.loadHTMLString(page.html, baseURL: page.baseURL)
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

    func load(_ html: String, baseURL: URL, generation: Int, needsMermaid: Bool) {
        guard generation == requestGeneration else { return }
        lastPage = (html, baseURL, needsMermaid)
        setMermaidRuntimeInstalled(needsMermaid)
        webView.loadHTMLString(html, baseURL: baseURL)
    }

    /// Block every network subresource a document could reference (remote
    /// images, styles, fonts, media). The reader itself never needs the
    /// network; external link clicks still reach the browser through the
    /// navigation delegate.
    private static let offlineRuleJSON = """
    [{
      "trigger": {
        "url-filter": "^https?://",
        "resource-type": ["image", "style-sheet", "script", "font", "media", "raw", "svg-document"]
      },
      "action": { "type": "block" }
    }]
    """

    private func installOfflineRules() {
        WKContentRuleListStore.default()?.compileContentRuleList(
            forIdentifier: "mr-offline",
            encodedContentRuleList: Self.offlineRuleJSON) { [weak self] list, _ in
            guard let list else { return }
            DispatchQueue.main.async {
                self?.webView.configuration.userContentController.add(list)
            }
        }
    }

    /// Whether the mermaid runtime user script is currently installed. Plain
    /// documents must not carry it: the 3.4 MB bundle is evaluated on every
    /// navigation while installed.
    private var isMermaidRuntimeInstalled = false

    private func setMermaidRuntimeInstalled(_ needed: Bool) {
        let controller = webView.configuration.userContentController
        if needed {
            guard !isMermaidRuntimeInstalled,
                  let runtime = MarkdownRenderer.mermaidRuntime else { return }
            controller.addUserScript(WKUserScript(source: runtime,
                                                  injectionTime: .atDocumentStart,
                                                  forMainFrameOnly: true))
            isMermaidRuntimeInstalled = true
        } else if isMermaidRuntimeInstalled {
            // The controller API only removes all user scripts; MadReader
            // installs exactly this one, so this is equivalent.
            controller.removeAllUserScripts()
            isMermaidRuntimeInstalled = false
        }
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
            let source = DocumentLoader.loadSource(at: url)
            let needsMermaid = MarkdownRenderer.needsMermaid(source)
            let html = MarkdownRenderer.render(source: source, baseURL: base)
            DispatchQueue.main.async {
                coordinator.load(html, baseURL: base, generation: generation, needsMermaid: needsMermaid)
            }
        }
    }
}

/// Forwards scroll-spy updates from the rendered page (handler `mrActive`).
private final class ActiveHeadingProxy: NSObject, WKScriptMessageHandler {
    /// Always invoked on the main thread; an empty body means "no heading".
    var onActive: ((String?) -> Void)?

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard message.name == "mrActive" else { return }
        let raw = message.body as? String ?? ""
        DispatchQueue.main.async { self.onActive?(raw.isEmpty ? nil : raw) }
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

    /// Fires when the Web content process crashes; the coordinator replays
    /// the last page so the pane never stays blank.
    var onProcessTerminated: (() -> Void)?

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        onLoaded?()
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        onProcessTerminated?()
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
    /// Monotonic token; late JS replies from an older query are dropped
    /// instead of overwriting the current counter.
    @State private var evaluateGeneration = 0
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
        evaluateGeneration += 1
        let generation = evaluateGeneration
        coordinator.webView.evaluateJavaScript(js) { obj, _ in
            guard generation == evaluateGeneration,
                  let s = obj as? String,
                  let data = s.data(using: .utf8),
                  let r = try? JSONDecoder().decode(FindResult.self, from: data) else { return }
            result = r
        }
    }
}
