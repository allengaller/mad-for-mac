import SwiftUI

/// One heading of the current document, as collected by the page JS.
struct OutlineItem: Codable, Equatable, Identifiable {
    let level: Int
    let text: String
    let id: String

    var anchor: String { id }
}

/// Trailing inspector panel listing the document's headings; clicking scrolls
/// the reader to that heading via an injected JS anchor jump.
///
/// Presented at the scene level (see ContentView) so macOS gives it the same
/// floating rounded treatment as the leading sidebar — symmetric corners.
struct OutlinePanel: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        Group {
            if state.selectedFile == nil {
                hint("选择文件后在这里查看大纲", icon: "list.bullet.indent")
            } else if state.outline.isEmpty {
                hint("本文档没有标题", icon: "text.justify.left")
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(state.outline) { item in
                            Button {
                                jump(to: item)
                            } label: {
                                Text(item.text)
                                    .lineLimit(2)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.leading, CGFloat(item.level - 1) * 14)
                            }
                            .buttonStyle(.plain)
                            .font(item.level <= 1 ? .callout.weight(.semibold) : .callout)
                            .foregroundStyle(item.level <= 2 ? Color.primary : Color.secondary)
                            .padding(.vertical, 2)
                        }
                    }
                    .padding(12)
                }
            }
        }
    }

    private func hint(_ text: String, icon: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(.tertiary)
            Text(text)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }

    private func jump(to item: OutlineItem) {
        let anchor = Self.jsonString(item.anchor)
        ReaderCoordinator.shared.webView.evaluateJavaScript(
            "var el = document.getElementById(\(anchor)); el && el.scrollIntoView({ block: 'start' });",
            completionHandler: nil)
    }

    private static func jsonString(_ s: String) -> String {
        String(data: (try? JSONEncoder().encode(s)) ?? Data("".utf8), encoding: .utf8) ?? "\"\""
    }
}
