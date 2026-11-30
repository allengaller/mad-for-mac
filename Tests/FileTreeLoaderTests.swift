import Foundation

func runFileTreeLoaderTests(_ t: TestRunner) {
    t.begin("FileTreeLoader.shouldSkip")
    for name in [".git", ".svn", ".hg", "node_modules", ".build", "DerivedData", "build", ".obsidian", ".hidden"] {
        t.check(FileTreeLoader.shouldSkip(name), "跳过 \(name)")
    }
    for name in ["docs", "build-tools", "notes.md", "src"] {
        t.check(!FileTreeLoader.shouldSkip(name), "保留 \(name)")
    }

    t.begin("FileTreeLoader.loadChildren")
    let fm = FileManager.default
    let root = makeTemporaryDirectory()
    defer { try? fm.removeItem(at: root) }

    for dir in ["zeta", "Alpha", "node_modules", ".git"] {
        try! fm.createDirectory(at: root.appendingPathComponent(dir),
                                withIntermediateDirectories: false)
    }
    for file in ["b.md", "A.MD", "c.txt", ".hidden.md"] {
        _ = fm.createFile(atPath: root.appendingPathComponent(file).path, contents: Data())
    }

    let nodes = FileTreeLoader.loadChildren(of: root)
    t.equal(nodes.map(\.name), ["Alpha", "zeta", "A.MD", "b.md"],
            "文件夹优先 + 大小写不敏感排序；过滤隐藏/噪音目录/非 md")
    t.equal(nodes.map(\.kind), [.folder, .folder, .markdown, .markdown], "类型判定")

    let empty = root.appendingPathComponent("empty", isDirectory: true)
    try! fm.createDirectory(at: empty, withIntermediateDirectories: false)
    t.equal(FileTreeLoader.loadChildren(of: empty).count, 0, "空目录返回空列表")
    t.equal(FileTreeLoader.loadChildren(of: root.appendingPathComponent("missing")).count, 0,
            "不存在的目录返回空列表")
}