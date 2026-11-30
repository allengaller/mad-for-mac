import Foundation

func runFileNodeTests(_ t: TestRunner) {
    t.begin("FileNode.isMarkdownPath")
    t.check(FileNode.isMarkdownPath(URL(fileURLWithPath: "/a/readme.md")), "扩展名 .md")
    t.check(FileNode.isMarkdownPath(URL(fileURLWithPath: "/a/README.MD")), "大写扩展名 .MD")
    t.check(FileNode.isMarkdownPath(URL(fileURLWithPath: "/a/doc.markdown")), "扩展名 .markdown")
    t.check(FileNode.isMarkdownPath(URL(fileURLWithPath: "/a/doc.mdown")), "扩展名 .mdown")
    t.check(FileNode.isMarkdownPath(URL(fileURLWithPath: "/a/doc.mkd")), "扩展名 .mkd")
    t.check(!FileNode.isMarkdownPath(URL(fileURLWithPath: "/a/doc.txt")), "排除 .txt")
    t.check(!FileNode.isMarkdownPath(URL(fileURLWithPath: "/a/Makefile")), "排除无扩展名")

    t.begin("FileNode 身份（URL 相等 / 哈希）")
    let url = URL(fileURLWithPath: "/tmp/same.md")
    let a = FileNode(url: url)
    let b = FileNode(url: url)
    t.check(a == b, "相同 URL 相等")
    t.check(a.hashValue == b.hashValue, "相同 URL 哈希一致")
    t.check(Set([a, b]).count == 1, "Set 按 URL 去重")
    t.check(a != FileNode(url: URL(fileURLWithPath: "/tmp/other.md")), "不同 URL 不相等")

    t.begin("FileNode.kind(of:)")
    let dir = makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let md = dir.appendingPathComponent("note.md")
    let txt = dir.appendingPathComponent("note.txt")
    _ = FileManager.default.createFile(atPath: md.path, contents: Data())
    _ = FileManager.default.createFile(atPath: txt.path, contents: Data())
    t.equal(FileNode.kind(of: dir), .folder, "目录")
    t.equal(FileNode.kind(of: md), .markdown, "markdown 文件")
    t.equal(FileNode.kind(of: txt), .other, "其他文件")
    t.equal(FileNode.kind(of: dir.appendingPathComponent("gone.md")), .markdown,
            "不存在的 .md 仅凭扩展名判定")
}