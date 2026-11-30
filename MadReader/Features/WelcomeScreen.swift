import SwiftUI
import UniformTypeIdentifiers

/// Empty state: drop a folder here, pick one, or pick from recent.
struct WelcomeScreen: View {
    @EnvironmentObject private var state: AppState
    @State private var isTargeted = false

    var body: some View {
        VStack(spacing: 22) {
            Spacer()

            MadLogo()
                .frame(width: 96, height: 96)
                .shadow(color: .black.opacity(0.35), radius: 14, y: 6)

            VStack(spacing: 6) {
                Text("MadReader")
                    .font(.largeTitle.bold())
                Text("精简的 Markdown 阅读器")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }

            Button {
                openFolder()
            } label: {
                Label("选择目录…", systemImage: "folder.badge.plus")
                    .padding(.horizontal, 18).padding(.vertical, 9)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(.top, 6)

            Text("或把一个文件夹拖到这里")
                .font(.callout)
                .foregroundStyle(.tertiary)

            if !state.recentFolders.isEmpty {
                recentList
            }

            if !state.recentFiles.isEmpty {
                recentFilesList
            }

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(40)
        .background {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(isTargeted ? Color.accentColor : Color.clear, lineWidth: 3)
                .background(
                    RoundedRectangle(cornerRadius: 16)
                        .fill(isTargeted ? Color.accentColor.opacity(0.08) : Color.clear)
                )
                .padding(8)
        }
        .onDrop(of: [.fileURL], isTargeted: $isTargeted) { providers in
            handleDrop(providers)
        }
    }

    /// Centered under the main column — pills rather than a left-aligned list.
    private var recentList: some View {
        VStack(spacing: 8) {
            Text("最近打开")
                .font(.headline)
                .foregroundStyle(.secondary)
            ForEach(state.recentFolders.prefix(5), id: \.self) { url in
                Button {
                    state.open(url)
                } label: {
                    Label(url.lastPathComponent, systemImage: "clock.arrow.circlepath")
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(.quaternary, in: Capsule())
                }
                .buttonStyle(.plain)
                .help(url.path)
            }
        }
        .padding(.top, 10)
    }

    /// Recently opened documents, shown under the folder pills.
    private var recentFilesList: some View {
        VStack(spacing: 8) {
            Text("最近文件")
                .font(.headline)
                .foregroundStyle(.secondary)
            ForEach(state.recentFiles.prefix(5), id: \.self) { url in
                Button {
                    state.openFile(url)
                } label: {
                    Label(url.lastPathComponent, systemImage: "doc.text")
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(.quaternary, in: Capsule())
                }
                .buttonStyle(.plain)
                .help(url.path)
            }
        }
        .padding(.top, 10)
    }

    private func openFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "打开"
        panel.message = "选择一个包含 Markdown 文件的目录"
        if panel.runModal() == .OK, let url = panel.url {
            state.open(url)
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        provider.loadItem(forTypeIdentifier: "public.file-url", options: nil) { item, _ in
            guard let data = item as? Data,
                  let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) {
                DispatchQueue.main.async {
                    if isDir.boolValue { state.open(url) }
                    else if FileNode.kind(of: url) == .markdown {
                        state.openFile(url)
                    }
                }
            }
        }
        return true
    }
}

/// The "Mad" mark — one red angry face, flat comic ink style. Nothing else:
/// no badge, no props. Pure vectors, so it doubles as the Dock icon
/// (see appIconImage).
struct MadLogo: View {
    /// One ink color for the outline and features — keeps it poster-flat.
    private let ink = Color(red: 0.17, green: 0.08, blue: 0.04)
    /// Hot red face.
    private let red = Color(red: 0.94, green: 0.16, blue: 0.12)

    var body: some View {
        ZStack {
            Circle()
                .fill(red)
                .padding(2)
            Circle()
                .strokeBorder(ink, lineWidth: 5)
                .padding(2)

            brow.rotationEffect(.degrees(20)).offset(x: -19, y: -21)
            brow.rotationEffect(.degrees(-20)).offset(x: 19, y: -21)

            eye.offset(x: -15, y: -3)
            eye.offset(x: 15, y: -3)

            Frown()
                .stroke(ink, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .frame(width: 38, height: 16)
                .offset(y: 18)
        }
        .frame(width: 96, height: 96)
    }

    private var brow: some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous)
            .frame(width: 28, height: 8)
            .foregroundStyle(ink)
    }

    private var eye: some View {
        Ellipse()
            .fill(ink)
            .frame(width: 9, height: 12)
    }

    /// Render the mark at Dock-icon resolution. The mark is designed at 96pt
    /// with fixed-size features, so lay it out at 96 and scale up as a whole.
    @MainActor
    static func appIconImage() -> NSImage {
        let size = NSSize(width: 512, height: 512)
        let designSize: CGFloat = 96
        let view = NSHostingView(
            rootView: MadLogo()
                .frame(width: designSize, height: designSize)
                .scaleEffect(size.width / designSize)
                .frame(width: size.width, height: size.height)
        )
        view.frame = NSRect(origin: .zero, size: size)
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            return NSImage(size: size)
        }
        view.cacheDisplay(in: view.bounds, to: rep)
        let image = NSImage(size: size)
        image.addRepresentation(rep)
        return image
    }
}

/// The downturned angry mouth — a plain arc, stroke only.
private struct Frown: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + 4, y: rect.maxY - 1))
        p.addQuadCurve(to: CGPoint(x: rect.maxX - 4, y: rect.maxY - 1),
                       control: CGPoint(x: rect.midX, y: rect.minY + 2))
        return p
    }
}
