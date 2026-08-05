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
        </style>
        <script>\(marked)</script>
        <script>\(hljs)</script>
        </head>
        <body>
        <div id="content"></div>
        <script>
        (function () {
          var raw = document.getElementById('raw');
          var src = raw ? raw.textContent : "";
          // marked v12: configure, then parse.
          marked.setOptions({ gfm: true, breaks: false, headerIds: true, mangle: false });
          var html = marked.parse(src);
          document.getElementById('content').innerHTML = html;
          // Highlight all code blocks.
          if (window.hljs) {
            document.querySelectorAll('pre code').forEach(function (b) {
              try { window.hljs.highlightElement(b); } catch (e) {}
            });
          }
        })();
        </script>
        </body>
        </html>
        """
    }()

    /// Produce a full HTML string for the given Markdown `source`.
    /// `baseURL` lets relative images/links in the doc resolve against the file.
    static func render(source: String, baseURL: URL? = nil) -> String {
        // Embed the raw markdown in a <script type=text/markdown> element so the
        // JS reads it directly — no JSON-escaping pitfalls in the HTML body.
        let escaped = source
            .replacingOccurrences(of: "</", with: "<\\/")
        let payload = "<script id=\"raw\" type=\"text/markdown\">\(escaped)</script>"
        // Inject payload right before the rendering script (template ends with
        // the closing body/html; we splice payload in via replace of <body>).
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
