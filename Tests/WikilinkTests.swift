import Foundation

func runWikilinkTests(_ t: TestRunner) {
    let fm = FileManager.default
    let root = makeTemporaryDirectory()
    defer { try? fm.removeItem(at: root) }

    func makeFile(_ rel: String, _ contents: String = "x") {
        let url = root.appendingPathComponent(rel)
        try! fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try! contents.write(to: url, atomically: true, encoding: .utf8)
    }

    makeFile("wiki/90_学习/07_可视化/README.md")
    makeFile("wiki/概念/rlhf.md")
    makeFile("notes/deep/Guide.md")
    makeFile("notes/Guide.md")
    makeFile("notes/My Note.md")
    let doc = root.appendingPathComponent("wiki/90_学习/07_可视化/README.md")

    t.begin("Wikilinks.rewrite（解析）")
    let vaultLink = Wikilinks.rewrite("见 [[90_学习/07_可视化/README|速览]]。",
                                      documentURL: doc, root: root)
    t.check(vaultLink.contains("[速览](README.md)"), "库根相对路径解析为文档相对链接")

    let suffixLink = Wikilinks.rewrite("[[概念/rlhf]]", documentURL: doc, root: root)
    t.check(suffixLink.hasPrefix("[概念/rlhf](../../") && suffixLink.hasSuffix("/rlhf.md)"),
            "路径后缀匹配 + 上级目录（中文路径百分号编码）")

    let exactLink = Wikilinks.rewrite("[[wiki/概念/rlhf.md|RLHF]]", documentURL: doc, root: root)
    t.check(exactLink.hasPrefix("[RLHF](../../") && exactLink.hasSuffix("/rlhf.md)"),
            "带扩展名的完整路径")

    let sibling = Wikilinks.rewrite("[[README]]", documentURL: doc, root: root)
    t.check(sibling.contains("[README](README.md)"), "同目录同名文档")

    t.begin("Wikilinks.rewrite（不解析时保持原文）")
    t.equal(Wikilinks.rewrite("[[不存在的文档]]", documentURL: doc, root: root),
            "[[不存在的文档]]", "找不到目标时原样保留")
    t.equal(Wikilinks.rewrite("[[#仅锚点]]", documentURL: doc, root: root),
            "[[#仅锚点]]", "纯页内锚点不处理")
    t.equal(Wikilinks.rewrite("![[图片.png]]", documentURL: doc, root: root),
            "![[图片.png]]", "嵌入语法不改写")
    t.equal(Wikilinks.rewrite("没有链接", documentURL: doc, root: root),
            "没有链接", "无 wikilink 时原样返回")

    t.begin("Wikilinks.rewrite（跳过代码）")
    let fenced = "```md\n[[90_学习/07_可视化/README]]\n```\n正文 [[README]]"
    let fencedOut = Wikilinks.rewrite(fenced, documentURL: doc, root: root)
    t.check(fencedOut.contains("```md\n[[90_学习/07_可视化/README]]\n```"),
            "围栏代码块内不改写")
    t.check(fencedOut.contains("[README](README.md)"), "代码块外的链接仍改写")

    let inline = "行内 `[[README]]` 与 [[README]]"
    let inlineOut = Wikilinks.rewrite(inline, documentURL: doc, root: root)
    t.check(inlineOut.contains("`[[README]]`"), "行内代码不改写")
    t.equal(inlineOut.components(separatedBy: "[README](README.md)").count - 1, 1,
            "行内代码外的链接只改写一次")

    let tilde = "~~~text\n[[README]]\n~~~\n[[README]]"
    let tildeOut = Wikilinks.rewrite(tilde, documentURL: doc, root: root)
    t.check(tildeOut.contains("~~~text\n[[README]]\n~~~"), "波浪线围栏不改写")

    t.begin("Wikilinks.rewrite（转义与编码）")
    let encoded = Wikilinks.rewrite("[[My Note]]", documentURL: doc, root: root)
    t.check(encoded.contains("My%20Note.md"), "路径含空格时百分号编码")

    let display = Wikilinks.rewrite("[[概念/rlhf|带 ] 括号]]", documentURL: doc, root: root)
    t.check(display.contains("[带 \\] 括号]("), "显示文本中的 ] 被转义")

    t.begin("MarkdownPathIndex")
    let snapshot = MarkdownPathIndex.shared.snapshot(for: root)
    t.equal(snapshot.resolve("90_学习/07_可视化/README"),
            root.appendingPathComponent("wiki/90_学习/07_可视化/README.md").standardizedFileURL,
            "后缀解析到唯一目标")
    t.equal(snapshot.resolve("guide")?.lastPathComponent, "Guide.md", "同名取最短路径")
    t.equal(snapshot.resolve("missing"), nil, "不存在返回 nil")
    MarkdownPathIndex.shared.invalidate()
    t.equal(MarkdownPathIndex.shared.snapshot(for: root).resolve("概念/rlhf")?.lastPathComponent,
            "rlhf.md", "invalidate 后可重建")
}
