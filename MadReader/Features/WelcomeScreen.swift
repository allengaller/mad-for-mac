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
                        state.open(url.deletingLastPathComponent())
                        state.selectExplicitly(FileNode(url: url))
                    }
                }
            }
        }
        return true
    }
}

/// The "Mad" mark — flat comic style: paper badge, hot-red face in bold ink
/// outlines, lightning bolt. No gradients, no gloss; reads hand-drawn.
/// Pure vectors, so it doubles as the Dock icon (see appIconImage).
struct MadLogo: View {
    /// One ink color for every outline and feature — keeps it poster-flat.
    private let ink = Color(red: 0.17, green: 0.08, blue: 0.04)

    var body: some View {
        ZStack {
            badge
            face
            bolt
        }
        .aspectRatio(1, contentMode: .fit)
    }

    /// Bright yellow — the stage.
    private var badge: some View {
        RoundedRectangle(cornerRadius: 22, style: .continuous)
            .fill(Color(red: 1.00, green: 0.81, blue: 0.00))
    }

    /// Bright-red raging face, mouth wide open mid-shout.
    private var face: some View {
        ZStack {
            Circle()
                .fill(Color(red: 1.00, green: 0.23, blue: 0.19))
            Circle()
                .strokeBorder(ink, lineWidth: 5)

            // Eyes — squeezed whites with pupils, brows bearing down on them.
            eye(x: -14)
            eye(x: 14)

            MadBrow()
                .rotationEffect(.degrees(22))
                .offset(x: -14, y: -14)
            MadBrow()
                .rotationEffect(.degrees(-22))
                .offset(x: 14, y: -14)

            // Open shouting mouth — the bolt blasts out of it.
            ZStack {
                Ellipse()
                    .fill(ink)
                    .frame(width: 26, height: 18)
                Ellipse()
                    .fill(Color(red: 0.62, green: 0.06, blue: 0.06))
                    .frame(width: 14, height: 8)
                    .offset(y: 5)
            }
            .rotationEffect(.degrees(8))
            .offset(y: 16)

            // Manga anger vein 💢 on the temple.
            ZStack {
                Capsule().frame(width: 9, height: 3).rotationEffect(.degrees(45)).offset(x: -5, y: -5)
                Capsule().frame(width: 9, height: 3).rotationEffect(.degrees(-45)).offset(x: 5, y: -5)
                Capsule().frame(width: 9, height: 3).rotationEffect(.degrees(135)).offset(x: -5, y: 5)
                Capsule().frame(width: 9, height: 3).rotationEffect(.degrees(-135)).offset(x: 5, y: 5)
            }
            .foregroundStyle(ink)
            .offset(x: -30, y: -30)
        }
        .frame(width: 74, height: 74)
    }

    private func eye(x: CGFloat) -> some View {
        ZStack {
            Ellipse()
                .fill(.white)
                .frame(width: 13, height: 11)
            Circle()
                .fill(ink)
                .frame(width: 5.5, height: 5.5)
                .offset(y: 1)
        }
        .offset(x: x, y: -5)
    }

    /// A real lightning bolt, blasting out of the mouth toward the corner.
    private var bolt: some View {
        MadBolt()
            .fill(Color(red: 1.00, green: 0.87, blue: 0.10))
            .overlay(
                MadBolt()
                    .stroke(ink, style: StrokeStyle(lineWidth: 3.5, lineJoin: .round))
            )
            .frame(width: 28, height: 44)
            .rotationEffect(.degrees(40))
            .offset(x: 21, y: 22)
    }

    /// Render the mark at Dock-icon resolution. The mark is designed at 96pt
    /// with fixed-size features, so lay it out at 96 and scale up as a whole —
    /// laying out directly at 512 would leave the face tiny inside the badge.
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

/// One angry eyebrow — a bold rounded slab.
private struct MadBrow: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 3, style: .continuous)
            .frame(width: 21, height: 7)
            .foregroundStyle(Color(red: 0.17, green: 0.08, blue: 0.04))
    }
}

/// Classic zigzag lightning bolt.
private struct MadBolt: Shape {
    func path(in rect: CGRect) -> Path {
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height)
        }
        var p = Path()
        p.move(to: pt(0.62, 0.02))
        p.addLine(to: pt(0.16, 0.56))
        p.addLine(to: pt(0.42, 0.56))
        p.addLine(to: pt(0.30, 0.98))
        p.addLine(to: pt(0.84, 0.38))
        p.addLine(to: pt(0.52, 0.38))
        p.addLine(to: pt(0.80, 0.02))
        p.closeSubpath()
        return p
    }
}
