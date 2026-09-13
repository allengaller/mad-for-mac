import Foundation

/// Builds a complete HTML document for a Markdown source.
///
/// Rendering happens inside WKWebView using bundled `marked.js` (Markdown→HTML)
/// and `highlight.js` (syntax highlighting). This keeps the Swift side trivial
/// and zero-dependency, while giving best-in-class table/code/list support.
enum MarkdownRenderer {
    /// One-time bundle lookup; caches the assembled template.
    private static let template: String = {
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
          // Highlight all code blocks.
          if (window.hljs) {
            document.querySelectorAll('pre code').forEach(function (b) {
              try { window.hljs.highlightElement(b); } catch (e) {}
            });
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
        // In-document find: restore the pristine HTML, then wrap every match
        // in a <mark>. Text-node only (no cross-element matches) — fine for
        // prose and code lines.
        window.__mrFind = function (q) {
          var content = document.getElementById('content');
          if (!content) { return JSON.stringify({ count: 0, index: -1 }); }
          if (!window.__mdOriginal) { window.__mdOriginal = content.innerHTML; }
          content.innerHTML = window.__mdOriginal;
          window.__mrMarks = [];
          window.__mrIndex = -1;
          var count = 0;
          if (q) {
            var ql = q.toLowerCase();
            var walker = document.createTreeWalker(content, NodeFilter.SHOW_TEXT, null);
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
          var content = document.getElementById('content');
          if (content && window.__mdOriginal) { content.innerHTML = window.__mdOriginal; }
          window.__mrMarks = [];
          window.__mrIndex = -1;
        };
        </script>
        </body>
        </html>
        """
    }()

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

    private static func load(_ name: String, ext: String) -> String {
        guard let url = Bundle.main.url(forResource: name, withExtension: ext),
              let data = try? Data(contentsOf: url),
              let str = String(data: data, encoding: .utf8) else {
            return "/* missing: \(name).\(ext) */"
        }
        return str
    }
}
