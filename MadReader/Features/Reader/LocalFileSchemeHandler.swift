import Foundation
import WebKit

/// Serves local files under the currently allowed document directory through a
/// custom scheme (`madres://`). `loadHTMLString` cannot grant file read access
/// to relative subresources, so the page base URL points here instead of
/// `file://`; that keeps relative images (and sibling-file links) working.
final class LocalFileSchemeHandler: NSObject, WKURLSchemeHandler {
    static let scheme = "madres"

    private static let notFound = NSError(domain: "MadReader.LocalFile", code: 404)

    private let lock = NSLock()
    private var allowedRoot: URL?

    /// Directory the page may read from. Updated per document load.
    func setRoot(_ url: URL?) {
        lock.lock()
        allowedRoot = url?.standardizedFileURL
        lock.unlock()
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        lock.lock()
        let root = allowedRoot
        lock.unlock()

        guard let url = urlSchemeTask.request.url, let root else {
            urlSchemeTask.didFailWithError(Self.notFound)
            return
        }
        let file = URL(fileURLWithPath: url.path).standardizedFileURL
        let rootPath = root.path
        guard file.path == rootPath || file.path.hasPrefix(rootPath + "/"),
              let data = try? Data(contentsOf: file) else {
            urlSchemeTask.didFailWithError(Self.notFound)
            return
        }
        let response = URLResponse(url: url,
                                   mimeType: Self.mimeType(for: file),
                                   expectedContentLength: data.count,
                                   textEncodingName: nil)
        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(data)
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}

    private static func mimeType(for url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        case "svg": return "image/svg+xml"
        case "bmp": return "image/bmp"
        case "ico": return "image/x-icon"
        case "css": return "text/css"
        case "js": return "text/javascript"
        case "md", "markdown", "txt": return "text/plain"
        default: return "application/octet-stream"
        }
    }
}