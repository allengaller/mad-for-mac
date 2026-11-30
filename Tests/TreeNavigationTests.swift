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
}