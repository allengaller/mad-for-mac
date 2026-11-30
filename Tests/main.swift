import Darwin
import Foundation

// Minimal assertion harness: compiled by `make test` with swiftc alone, so it
// runs on Command Line Tools without XCTest or a full Xcode installation.

var checks = 0
var failures = 0

func check(_ condition: Bool, _ name: String,
           file: StaticString = #filePath, line: UInt = #line) {
    checks += 1
    if !condition {
        failures += 1
        print("FAIL  \(name)  (\(file):\(line))")
    }
}

func checkEqual<T: Equatable>(_ lhs: T, _ rhs: T, _ name: String,
                              file: StaticString = #filePath, line: UInt = #line) {
    checks += 1
    if lhs != rhs {
        failures += 1
        print("FAIL  \(name)\n      got:      \(String(describing: lhs))\n      expected: \(String(describing: rhs))  (\(file):\(line))")
    }
}

func section(_ name: String) { print("— \(name)") }

// MARK: - FileNode.isMarkdownPath

section("FileNode.isMarkdownPath")
check(FileNode.isMarkdownPath(URL(fileURLWithPath: "/a/readme.md")), "扩展名 .md")
check(FileNode.isMarkdownPath(URL(fileURLWithPath: "/a/README.MD")), "大写扩展名 .MD")
check(FileNode.isMarkdownPath(URL(fileURLWithPath: "/a/doc.markdown")), "扩展名 .markdown")
check(FileNode.isMarkdownPath(URL(fileURLWithPath: "/a/doc.mdown")), "扩展名 .mdown")
check(FileNode.isMarkdownPath(URL(fileURLWithPath: "/a/doc.mkd")), "扩展名 .mkd")
check(!FileNode.isMarkdownPath(URL(fileURLWithPath: "/a/doc.txt")), "排除 .txt")
check(!FileNode.isMarkdownPath(URL(fileURLWithPath: "/a/Makefile")), "排除无扩展名")

// MARK: - FileTreeLoader.shouldSkip

section("FileTreeLoader.shouldSkip")
for name in [".git", ".svn", ".hg", "node_modules", ".build", "DerivedData", "build", ".obsidian", ".hidden"] {
    check(FileTreeLoader.shouldSkip(name), "跳过 \(name)")
}
for name in ["docs", "build-tools", "notes.md", "src"] {
    check(!FileTreeLoader.shouldSkip(name), "保留 \(name)")
}

// MARK: - FileTreeLoader.loadChildren

section("FileTreeLoader.loadChildren")
do {
    let fm = FileManager.default
    let root = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("madreader-tests-\(UUID().uuidString)")
    try! fm.createDirectory(at: root, withIntermediateDirectories: true)
    for dir in ["zeta", "Alpha", "node_modules"] {
        try! fm.createDirectory(at: root.appendingPathComponent(dir), withIntermediateDirectories: false)
    }
    for file in ["b.md", "A.MD", "c.txt"] {
        _ = fm.createFile(atPath: root.appendingPathComponent(file).path, contents: Data())
    }

    let nodes = FileTreeLoader.loadChildren(of: root)
    checkEqual(nodes.map(\.name), ["Alpha", "zeta", "A.MD", "b.md"],
               "文件夹优先 + 大小写不敏感排序 + 过滤非 md 与噪音目录")
    checkEqual(nodes.map(\.kind), [.folder, .folder, .markdown, .markdown], "类型判定")
    try? fm.removeItem(at: root)
}

// MARK: - MarkdownRenderer.needsMermaid

section("MarkdownRenderer.needsMermaid")
check(MarkdownRenderer.needsMermaid("```mermaid\ngraph TD\nA-->B\n```"), "标准 fenced mermaid")
check(MarkdownRenderer.needsMermaid("~~~mermaid\nsequenceDiagram\n~~~"), "波浪线 fence")
check(MarkdownRenderer.needsMermaid("> 引用\n> ```mermaid\n> graph TD\n> ```"), "引用块内")
check(MarkdownRenderer.needsMermaid("  ```mermaid\ngraph TD\n  ```"), "缩进 fence")
check(!MarkdownRenderer.needsMermaid("介绍 mermaid 这个工具"), "正文提及不误判")
check(!MarkdownRenderer.needsMermaid("```swift\nlet x = 1\n```"), "其他语言块")
check(!MarkdownRenderer.needsMermaid("```mermaidx\ngraph TD\n```"), "语言名需词边界")

// MARK: - DocumentLoader.decode

section("DocumentLoader.decode")
checkEqual(DocumentLoader.decode(Data("你好".utf8)), "你好", "UTF-8")
checkEqual(DocumentLoader.decode(Data([0xEF, 0xBB, 0xBF]) + Data("你好".utf8)), "你好", "UTF-8 BOM 去除")
checkEqual(DocumentLoader.decode(Data([0xD6, 0xD0, 0xCE, 0xC4])), "中文", "GB18030")
checkEqual(DocumentLoader.decode(Data([0xFF, 0xFE, 0x2D, 0x4E, 0x87, 0x65])), "中文", "UTF-16LE BOM")
checkEqual(DocumentLoader.decode(Data()), "", "空文件")

// MARK: - MarkdownRenderer.render（payload 安全性）

section("MarkdownRenderer.render")
let hostile = "</script><script>alert(1)</script>"
let hostileHTML = MarkdownRenderer.render(source: hostile, baseURL: nil)
check(hostileHTML.contains("__mdSource"), "包含 __mdSource payload")
check(!hostileHTML.contains("</script><script>alert(1)"), "payload 不能逃逸出 <script>")
check(hostileHTML.contains("<\\/script>"), "转义后原文可还原")
let u2028HTML = MarkdownRenderer.render(source: "a\u{2028}b", baseURL: nil)
check(u2028HTML.contains("\\u2028"), "U+2028 已转义")
check(u2028HTML.contains("document.getElementById('content')"), "模板结构完整")

// MARK: - Summary

print(failures == 0
      ? "OK: \(checks) checks passed"
      : "FAILED: \(failures)/\(checks) checks")
exit(failures == 0 ? 0 : 1)