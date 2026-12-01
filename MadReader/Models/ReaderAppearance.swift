import Foundation

/// Reader typography preferences, persisted as JSON in UserDefaults.
struct ReaderAppearance: Codable, Equatable {
    var fontSize: Double = 15
    var pageWidth: Double = 760
    var sepia = false

    static let defaultFontSize: Double = 15
    static let defaultPageWidth: Double = 760
    static let fontRange: ClosedRange<Double> = 12...24
    static let widthRange: ClosedRange<Double> = 560...1000

    var clamped: ReaderAppearance {
        var copy = self
        copy.fontSize = min(max(fontSize, Self.fontRange.lowerBound), Self.fontRange.upperBound)
        copy.pageWidth = min(max(pageWidth, Self.widthRange.lowerBound), Self.widthRange.upperBound)
        return copy
    }

    func adjustingFontSize(by delta: Double) -> ReaderAppearance {
        var copy = self
        copy.fontSize = min(max(fontSize + delta, Self.fontRange.lowerBound),
                            Self.fontRange.upperBound)
        return copy
    }

    func adjustingPageWidth(by delta: Double) -> ReaderAppearance {
        var copy = self
        copy.pageWidth = min(max(pageWidth + delta, Self.widthRange.lowerBound),
                             Self.widthRange.upperBound)
        return copy
    }

    /// Inline CSS appended after page.css. Sepia swaps the palette variables,
    /// so the rest of the stylesheet follows automatically.
    var css: String {
        var parts = ["body{font-size:\(format(fontSize))px;max-width:\(format(pageWidth))px}"]
        if sepia {
            parts.append("""
            :root{--bg:#f5ecd7;--fg:#3f3222;--fg-muted:#7a6a52;--link:#8a5a2b;\
            --border:#d9c9a8;--code-bg:#efe4cc;--blockquote-fg:#6b5a42;\
            --blockquote-border:#c9b28a;--table-stripe:#f0e6d2;--rule:#d9c9a8}
            """)
        }
        return parts.joined(separator: "\n")
    }

    private func format(_ value: Double) -> String {
        String(format: "%.0f", value)
    }
}

extension ReaderAppearance {
    private static let storageKey = "MR.appearance"

    static func load(defaults: UserDefaults = .standard) -> ReaderAppearance {
        guard let data = defaults.data(forKey: storageKey),
              let value = try? JSONDecoder().decode(ReaderAppearance.self, from: data)
        else { return ReaderAppearance() }
        return value.clamped
    }

    func save(defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.storageKey)
    }
}