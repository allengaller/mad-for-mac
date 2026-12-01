import SwiftUI

/// ⌘P quick-open palette: fuzzy-filters the folder-wide markdown index.
/// Enter opens the highlighted entry; click works too; Esc closes.
struct QuickOpenPanel: View {
    @EnvironmentObject private var state: AppState
    @State private var query = ""
    @State private var selection = 0
    @FocusState private var focused: Bool

    private var matches: [QuickOpenEntry] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return Array(state.quickOpenEntries.prefix(12)) }
        return state.quickOpenEntries
            .compactMap { entry -> (QuickOpenEntry, Int)? in
                guard let score = FuzzyMatcher.score(query: trimmed,
                                                     candidate: entry.relativePath)
                else { return nil }
                return (entry, score)
            }
            .sorted { $0.1 > $1.1 }
            .prefix(12)
            .map(\.0)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "bolt.magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("快速打开（⌘P）…", text: $query)
                    .textFieldStyle(.plain)
                    .focused($focused)
                    .onSubmit { openSelection() }
                    .onExitCommand { state.closeQuickOpen() }
                    .onKeyPress(.return) { openSelection(); return .handled }
                    .onKeyPress(.escape) { state.closeQuickOpen(); return .handled }
                    .onKeyPress(.downArrow) { moveSelection(1); return .handled }
                    .onKeyPress(.upArrow) { moveSelection(-1); return .handled }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            Divider()

            if state.isQuickOpenIndexing && state.quickOpenEntries.isEmpty {
                ProgressView()
                    .controlSize(.small)
                    .padding(18)
            } else if matches.isEmpty {
                Text(state.quickOpenEntries.isEmpty ? "索引为空" : "无匹配")
                    .foregroundStyle(.secondary)
                    .padding(18)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(matches.enumerated()), id: \.element.id) { index, entry in
                            Button {
                                state.openQuickOpen(entry)
                            } label: {
                                row(entry, isSelected: index == selection)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 320)
            }
        }
        .frame(width: 540)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(.quaternary, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.25), radius: 18, y: 8)
        .onAppear {
            query = ""
            selection = 0
        }
        .task {
            // Focus once the overlay is installed; immediately is too early
            // and the sidebar's filter field keeps first responder.
            try? await Task.sleep(nanoseconds: 80_000_000)
            focused = true
        }
        .onChange(of: query) { _, _ in selection = 0 }
        .background {
            // Return / Esc key equivalents backed by AppKit, so they work
            // regardless of how the focused NSTextField handles the keys.
            Group {
                Button("") { openSelection() }
                    .keyboardShortcut(.defaultAction)
                Button("") { state.closeQuickOpen() }
                    .keyboardShortcut(.cancelAction)
            }
            .frame(width: 0, height: 0)
            .opacity(0)
        }
    }

    private func row(_ entry: QuickOpenEntry, isSelected: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "doc.text")
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.url.lastPathComponent)
                    .lineLimit(1)
                Text(entry.relativePath)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(isSelected ? Color.accentColor.opacity(0.18) : Color.clear)
        .contentShape(Rectangle())
    }

    private func openSelection() {
        let list = matches
        guard !list.isEmpty else { return }
        state.openQuickOpen(list[min(max(selection, 0), list.count - 1)])
    }

    private func moveSelection(_ delta: Int) {
        let count = matches.count
        guard count > 0 else { return }
        selection = min(max(selection + delta, 0), count - 1)
    }
}