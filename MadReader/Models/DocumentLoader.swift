import Foundation

/// Reads Markdown sources from disk with encoding detection, so legacy
/// documents (GB18030 / UTF-16 / UTF-8 with BOM) open correctly instead of
/// being reported as unreadable.
enum DocumentLoader {
    static let unreadablePlaceholder = "（无法读取文件）"

    /// Read and decode the file at `url`. Never throws: failures return the
    /// placeholder so the reader pane always shows something meaningful.
    static func loadSource(at url: URL) -> String {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else {
            return unreadablePlaceholder
        }
        return decode(data)
    }

    /// Decoding order: UTF-16 (BOM only) → strict UTF-8 → GB18030 → Latin-1.
    /// GB18030 covers GBK/GB2312, common in older Chinese repositories;
    /// Latin-1 never fails, so decoding always terminates with a usable string.
    static func decode(_ data: Data) -> String {
        // UTF-16 is only trusted with a BOM — without one, arbitrary even-length
        // data would "decode" as garbage.
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            if let s = String(data: data, encoding: .utf16) { return stripBOM(s) }
        }
        if let s = String(data: data, encoding: .utf8) { return stripBOM(s) }
        let gb18030 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        if let s = String(data: data, encoding: gb18030) { return stripBOM(s) }
        if let s = String(data: data, encoding: .isoLatin1) { return stripBOM(s) }
        return String(decoding: data, as: UTF8.self)
    }

    private static func stripBOM(_ s: String) -> String {
        s.hasPrefix("\u{FEFF}") ? String(s.dropFirst()) : s
    }
}