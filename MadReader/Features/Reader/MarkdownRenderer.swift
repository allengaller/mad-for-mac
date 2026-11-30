import Foundation

/// Builds a complete HTML document for a Markdown source.
///
/// Rendering happens inside WKWebView using bundled `marked.js` (Markdown→HTML)
/// and `highlight.js` (syntax highlighting). `mermaid.js` is not part of the
/// page: the reader injects it as a document-start user script only for
/// documents that contain a diagram (see `needsMermaid`), keeping navigation
/// payloads at ~170 KB instead of ~3.7 MB. Everything is local — the WebView
/// never hits the network.
enum MarkdownRenderer {
    /// One-time template assembly (marked + highlight.js + page CSS inline).
    private static let template = buildTemplate()

    /// Source of the bundled mermaid runtime, cached for the process lifetime.
    /// Injected by the reader as a user script; nil when the resource is
    /// missing, in which case diagrams gracefully stay plain code blocks.
    static let mermaidRuntime: String? = Bundle.main
        .url(forResource: "mermaid.min", withExtension: "js")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) }

    /// Produce a full HTML string for the given Markdown `source`.
    /// `baseURL` lets relative images/links in the doc resolve against the file.
    static func render(source: String, baseURL: URL? = nil) -> String {
        // Embed the markdown as a JSON string (JSON string literals are valid
        // JS). Escaping "</" afterwards is JSON-legal ("\/"), so the payload
        // can never break out of the <script> element, and the decoded source
        // is byte-identical — closing HTML tags in the doc survive untouched
        // (the old blanket "</"-escape visibly corrupted them).
        var json = String(data: (try? JSONEncoder().encode(source)) ?? Data(), encoding: .utf8) ?? "\"\""
        json = json
            .replacingOccurrences(of: "</", with: "<\\/")
            .replacingOccurrences(of: "\u{2028}", with: "\\u2028")
            .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
        let payload = "<script>window.__mdSource = \(json);</script>"
        // Inject payload right after the content div (the rendering script
        // below reads window.__mdSource).
        return template.replacingOccurrences(of: "<div id=\"content\"></div>",
                                             with: "<div id=\"content\"></div>\n" + payload)
    }

    /// Whether the Markdown has at least one fenced ```mermaid block (also
    /// inside blockquotes / list items, whose fences carry `>`, indentation
    /// or a list marker); the reader uses this to decide whether to inject
    /// the mermaid runtime.
    static func needsMermaid(_ source: String) -> Bool {
        guard source.contains("mermaid") else { return false }
        return source.range(of: #"(?m)^[ \t>]*(?:(?:[-*+]|\d+[.)])[ \t]+)?(?:`{3,}|~{3,})[ \t]*mermaid\b"#,
                            options: .regularExpression) != nil
    }

    private static func buildTemplate() -> String {
        let marked = load("marked.min", ext: "js")
        let hljs = load("highlight.min", ext: "js")
        let css = load("page", ext: "css")
        let hlLight = load("highlight-light", ext: "css")
        let hlDark = load("highlight-dark", ext: "css")

        return """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta name="color-scheme" content="light dark">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <style>
        \(css)
        /* Code highlighting: pick theme by color scheme. */
        @media (prefers-color-scheme: light)  { \(hlLight) }
        @media (prefers-color-scheme: dark)   { \(hlDark) }
        /* In-document find marks. */
        mark.mr-find { background: #ffe28a; color: inherit; border-radius: 2px; padding: 0 1px; }
        mark.mr-current { background: #ff9500; color: #fff; }
        @media (prefers-color-scheme: dark) { mark.mr-find { background: rgba(255, 205, 60, 0.35); } }
        </style>
        <script>\(marked)</script>
        <script>\(hljs)</script>
        </head>
        <body>
        <div id="content"></div>
        <script>
        (function () {
          var content = document.getElementById('content');
          if (!content) { return; }
          var src = window.__mdSource || "";
          if (!window.marked) { content.textContent = src; return; }
          // Configure, then parse; fall back to plain text on any failure so
          // the pane never ends up blank.
          try {
            marked.setOptions({ gfm: true, breaks: false, headerIds: true, mangle: false });
            content.innerHTML = marked.parse(src);
          } catch (e) {
            content.textContent = src;
            return;
          }
          // Mermaid: swap each ```mermaid block for a host div carrying the
          // original source (kept in data-src for live theme re-renders).
          var diagramCount = 0;
          if (window.mermaid) {
            var blocks = content.querySelectorAll('pre > code.language-mermaid');
            for (var i = 0; i < blocks.length; i++) {
              var pre = blocks[i].parentNode;
              var host = document.createElement('div');
              host.className = 'mermaid';
              // mermaid.run() parses the host's text content; data-src keeps
              // the source around for theme-change re-renders.
              host.setAttribute('data-src', blocks[i].textContent);
              host.textContent = blocks[i].textContent;
              pre.parentNode.replaceChild(host, pre);
              diagramCount += 1;
            }
          }
          // Highlight all remaining code blocks (diagram hosts are gone).
          if (window.hljs) {
            content.querySelectorAll('pre code').forEach(function (b) {
              try { window.hljs.highlightElement(b); } catch (e) {}
            });
          }
          if (window.mermaid && diagramCount > 0) {
            renderDiagrams();
            // Diagram colors are baked into the SVG, so reset each host to
            // its source and re-render when the color scheme flips.
            if (window.matchMedia) {
              var mq = window.matchMedia('(prefers-color-scheme: dark)');
              var onChange = function () {
                var hosts = content.querySelectorAll('.mermaid');
                for (var i = 0; i < hosts.length; i++) {
                  hosts[i].removeAttribute('data-processed');
                  hosts[i].textContent = hosts[i].getAttribute('data-src') || '';
                }
                renderDiagrams();
              };
              if (mq.addEventListener) { mq.addEventListener('change', onChange); }
              else if (mq.addListener) { mq.addListener(onChange); }
            }
          }

          function renderDiagrams() {
            if (!window.mermaid) { return; }
            var hosts = content.querySelectorAll('.mermaid');
            if (!hosts.length) { return; }
            var dark = window.matchMedia && window.matchMedia('(prefers-color-scheme: dark)').matches;
            try {
              window.mermaid.initialize({
                startOnLoad: false,
                securityLevel: 'strict',
                theme: dark ? 'dark' : 'default',
                fontFamily: getComputedStyle(document.body).fontFamily || 'sans-serif',
                flowchart: { useMaxWidth: true },
                sequence: { useMaxWidth: true, wrap: true },
                gantt: { useMaxWidth: true }
              });
              // Async by design; on failure mermaid renders its own error
              // diagram in place, leaving the rest of the page intact.
              window.mermaid.run({ nodes: Array.prototype.slice.call(hosts) })
                .catch(function () {});
            } catch (e) {}
          }
        })();
        </script>
        <script>
        // Collect the heading outline (read by the app via evaluateJavaScript).
        (function () {
          var content = document.getElementById('content');
          if (!content) { return; }
          var outline = [];
          var nodes = content.querySelectorAll('h1,h2,h3,h4');
          for (var i = 0; i < nodes.length; i++) {
            var h = nodes[i];
            var id = 'mr-h-' + i;
            h.id = id;
            outline.push({ level: parseInt(h.tagName.slice(1), 10), text: h.textContent, id: id });
          }
          window.__mrOutline = outline;
        })();
        </script>
        <script>
        // Scroll spy for the article TOC: report the heading at the top of the
        // viewport to the native side (mrActive handler), so the left column
        // can accent the active section like mad-for-web.
        (function () {
          if (!window.webkit || !window.webkit.messageHandlers ||
              !window.webkit.messageHandlers.mrActive) { return; }
          var content = document.getElementById('content');
          if (!content) { return; }
          var handler = window.webkit.messageHandlers.mrActive;
          var last = null;
          var scheduled = false;
          function report() {
            scheduled = false;
            var headings = content.querySelectorAll('h1,h2,h3,h4');
            var current = null;
            for (var i = 0; i < headings.length; i++) {
              if (headings[i].getBoundingClientRect().top > 72) { break; }
              current = headings[i];
            }
            var id = current ? current.id : '';
            if (id !== last) { last = id; try { handler.postMessage(id); } catch (e) {} }
          }
          function schedule() {
            if (scheduled) { return; }
            scheduled = true;
            if (window.requestAnimationFrame) { window.requestAnimationFrame(report); }
            else { setTimeout(report, 50); }
          }
          window.addEventListener('scroll', schedule, { passive: true });
          window.addEventListener('resize', schedule, { passive: true });
          report();
        })();
        </script>
        <script>
        // In-document find: unwrap the previous round of <mark>s in place —
        // never re-parse the whole DOM, so mermaid SVGs survive untouched —
        // then wrap every text match. Diagram text is skipped: HTML <mark>s
        // inside SVG would corrupt it. Text-node only (no cross-element
        // matches) — fine for prose and code lines.
        function mrUnwrapMarks() {
          var content = document.getElementById('content');
          if (content) {
            var marks = content.querySelectorAll('mark.mr-find');
            for (var i = 0; i < marks.length; i++) {
              var m = marks[i];
              var parent = m.parentNode;
              parent.replaceChild(document.createTextNode(m.textContent), m);
              parent.normalize();
            }
          }
          window.__mrMarks = [];
          window.__mrIndex = -1;
        }
        window.__mrFind = function (q) {
          var content = document.getElementById('content');
          if (!content) { return JSON.stringify({ count: 0, index: -1 }); }
          mrUnwrapMarks();
          var count = 0;
          if (q) {
            var ql = q.toLowerCase();
            var walker = document.createTreeWalker(content, NodeFilter.SHOW_TEXT, {
              acceptNode: function (node) {
                var p = node.parentElement;
                if (p && p.closest && p.closest('.mermaid')) {
                  return NodeFilter.FILTER_REJECT;
                }
                return NodeFilter.FILTER_ACCEPT;
              }
            });
            var textNodes = [];
            while (walker.nextNode()) { textNodes.push(walker.currentNode); }
            for (var t = 0; t < textNodes.length; t++) {
              var node = textNodes[t];
              var text = node.nodeValue;
              var lower = text.toLowerCase();
              var pos = lower.indexOf(ql);
              if (pos < 0) { continue; }
              var frag = document.createDocumentFragment();
              var last = 0;
              while (pos >= 0) {
                frag.appendChild(document.createTextNode(text.slice(last, pos)));
                var mark = document.createElement('mark');
                mark.className = 'mr-find';
                mark.textContent = text.slice(pos, pos + ql.length);
                frag.appendChild(mark);
                window.__mrMarks.push(mark);
                last = pos + ql.length;
                pos = lower.indexOf(ql, last);
              }
              frag.appendChild(document.createTextNode(text.slice(last)));
              node.parentNode.replaceChild(frag, node);
            }
            count = window.__mrMarks.length;
            if (count > 0) {
              window.__mrIndex = 0;
              window.__mrMarks[0].classList.add('mr-current');
              window.__mrMarks[0].scrollIntoView({ block: 'center' });
            }
          }
          return JSON.stringify({ count: count, index: window.__mrIndex });
        };
        window.__mrFindStep = function (step) {
          var marks = window.__mrMarks || [];
          if (!marks.length) { return JSON.stringify({ count: 0, index: -1 }); }
          var cur = window.__mrIndex;
          marks[cur].classList.remove('mr-current');
          cur = (cur + step + marks.length) % marks.length;
          window.__mrIndex = cur;
          marks[cur].classList.add('mr-current');
          marks[cur].scrollIntoView({ block: 'center' });
          return JSON.stringify({ count: marks.length, index: cur });
        };
        window.__mrClear = function () {
          mrUnwrapMarks();
        };
        </script>
        </body>
        </html>
        """
    }

    private static func load(_ name: String, ext: String) -> String {
        guard let url = Bundle.main.url(forResource: name, withExtension: ext),
              let data = try? Data(contentsOf: url),
              let str = String(data: data, encoding: .utf8) else {
            return "/* missing: \(name).\(ext) */"
        }
        return str
    }
}