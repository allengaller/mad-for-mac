import SwiftUI

/// One heading of the current document, as collected by the page JS.
struct OutlineItem: Codable, Equatable, Identifiable {
    let level: Int
    let text: String
    let id: String

    var anchor: String { id }
}

/// Article TOC column shown left of the reader (mad-for-web layout). The page
/// reports the heading at the top of the viewport through the `mrActive`
/// message handler; the active entry is accented, clicking scrolls to it.
struct OutlinePanel: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text("目录")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 2)
                Spacer(minLength: 0)
                Button {
                    state.isOutlineVisible = false
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("收起目录（⇧⌘T）")
            }
            .padding(.horizontal, 10)
            .padding(.top, 10)
            .padding(.bottom, 6)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(state.outline) { item in
                        OutlineRow(item: item, isActive: state.activeOutlineID == item.id) {
                            jump(to: item)
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 10)
            }
        }
        .frame(maxHeight: .infinity)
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

/// One TOC entry: indented by heading level, accent bar + color when active.
private struct OutlineRow: View {
    let item: OutlineItem
    let isActive: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 0) {
                RoundedRectangle(cornerRadius: 1)
                    .fill(isActive ? Color.accentColor : Color.clear)
                    .frame(width: 2)
                Text(item.text)
                    .font(.system(size: 12.5, weight: isActive ? .semibold : .regular))
                    .foregroundStyle(isActive ? Color.accentColor
                                              : (item.level <= 2 ? Color.primary : Color.secondary))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, CGFloat(min(item.level, 4) - 1) * 12 + 6)
                    .padding(.trailing, 6)
            }
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}