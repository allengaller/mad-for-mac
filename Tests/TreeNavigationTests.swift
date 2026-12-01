import Foundation

func runTreeNavigationTests(_ t: TestRunner) {
    func node(_ path: String, _ kind: FileNode.Kind) -> FileNode {
        FileNode(url: URL(fileURLWithPath: path),
                 name: (path as NSString).lastPathComponent, kind: kind)
    }

    t.begin("TreeNavigation.flattenVisible")
    let root = node("/r", .folder)
    let sub = node("/r/sub", .folder)
    let a = node("/r/a.md", .markdown)
    let b = node("/r/sub/b.md", .markdown)
    root.children = [sub, a]
    sub.children = [b]

    t.equal(TreeNavigation.flattenVisible(root: root, expanded: []).count, 0,
            "根未展开时不产出任何行")
    t.equal(TreeNavigation.flattenVisible(root: root, expanded: [root.url]).map(\.name),
            ["sub", "a.md"], "展开根：折叠的子目录只出现自身")
    t.equal(TreeNavigation.flattenVisible(root: root, expanded: [root.url, sub.url]).map(\.name),
            ["sub", "b.md", "a.md"], "深度优先展开")
    t.equal(TreeNavigation.flattenVisible(root: root, expanded: [sub.url]).count, 0,
            "根未展开时子目录的展开状态无效")

    t.begin("TreeNavigation.advance")
    t.equal(TreeNavigation.advance(index: nil, count: 5, delta: 1), 0, "无选中 +1 → 首项")
    t.equal(TreeNavigation.advance(index: nil, count: 5, delta: -1), 0, "无选中 -1 → 首项")
    t.equal(TreeNavigation.advance(index: 2, count: 5, delta: 1), 3, "中间 +1")
    t.equal(TreeNavigation.advance(index: 4, count: 5, delta: 1), 4, "末尾 +1 钳制")
    t.equal(TreeNavigation.advance(index: 0, count: 5, delta: -1), 0, "开头 -1 钳制")
    t.equal(TreeNavigation.advance(index: nil, count: 0, delta: 1), nil, "空列表返回 nil")

    t.begin("TreeNavigation.preferredEntry")
    let readme = node("/r/README.md", .markdown)
    let index = node("/r/index.md", .markdown)
    let guide = node("/r/guide.md", .markdown)
    let docs = node("/r/docs", .folder)
    t.equal(TreeNavigation.preferredEntry(in: [guide, docs, readme, index])?.name,
            "README.md", "README 优先于 index 与其他文档")
    t.equal(TreeNavigation.preferredEntry(in: [guide, docs, index])?.name,
            "index.md", "无 README 时优先 index")
    t.equal(TreeNavigation.preferredEntry(in: [guide, docs])?.name,
            "guide.md", "都无时取第一个 markdown")
    t.equal(TreeNavigation.preferredEntry(in: [node("/r/README.markdown", .markdown)])?.name,
            "README.markdown", "任意 markdown 扩展名的 README 均命中")
    t.equal(TreeNavigation.preferredEntry(in: [docs]), nil, "没有文档时返回 nil")

    t.begin("TreeNavigation.loadedMarkdownFiles")
    t.equal(TreeNavigation.loadedMarkdownFiles(root: root, matching: "").map(\.name),
            ["b.md", "a.md"], "空查询返回全部已加载文档（深度优先）")
    t.equal(TreeNavigation.loadedMarkdownFiles(root: root, matching: "A").map(\.name),
            ["a.md"], "大小写不敏感文件名过滤")
    t.equal(TreeNavigation.loadedMarkdownFiles(root: root, matching: "zzz").count, 0,
            "无匹配返回空")
}