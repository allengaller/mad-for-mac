import Foundation

func runMarkdownRendererTests(_ t: TestRunner) {
    t.begin("MarkdownRenderer.needsMermaid")
    t.check(MarkdownRenderer.needsMermaid("```mermaid\ngraph TD\nA-->B\n```"), "标准 fenced mermaid")
    t.check(MarkdownRenderer.needsMermaid("~~~mermaid\nsequenceDiagram\n~~~"), "波浪线 fence")
    t.check(MarkdownRenderer.needsMermaid("> 引用\n> ```mermaid\n> graph TD\n> ```"), "引用块内")
    t.check(MarkdownRenderer.needsMermaid("  ```mermaid\ngraph TD\n  ```"), "缩进 fence")
    t.check(MarkdownRenderer.needsMermaid("- 列表\n- ```mermaid\ngraph TD\n  ```"), "无序列表标记")
    t.check(MarkdownRenderer.needsMermaid("1. ```mermaid\ngraph TD\n   ```"), "有序列表标记")
    t.check(MarkdownRenderer.needsMermaid("```mermaid\r\ngraph TD\r\n```"), "CRLF 换行")
    t.check(!MarkdownRenderer.needsMermaid("介绍 mermaid 这个工具"), "正文提及不误判")
    t.check(!MarkdownRenderer.needsMermaid("```swift\nlet x = 1\n```"), "其他语言块")
    t.check(!MarkdownRenderer.needsMermaid("```mermaidx\ngraph TD\n```"), "语言名需词边界")

    t.begin("MarkdownRenderer.render（payload 安全）")
    let hostile = "</script><script>alert(1)</script>"
    let html = MarkdownRenderer.render(source: hostile, baseURL: nil)
    t.check(html.contains("__mdSource"), "包含 __mdSource payload")
    t.check(!html.contains("</script><script>alert(1)"), "payload 不能逃逸出 <script>")
    t.check(html.contains("<\\/script>"), "转义后原文可还原")

    let separators = MarkdownRenderer.render(source: "a\u{2028}b\u{2029}c", baseURL: nil)
    t.check(separators.contains("\\u2028") && separators.contains("\\u2029"),
            "U+2028 / U+2029 已转义")

    t.begin("MarkdownRenderer.render（页面模板契约）")
    // These strings are the JS-bridge contract with the native side and the
    // find/outline/mermaid/reading-aid wiring; losing one silently breaks a
    // feature.
    let page = MarkdownRenderer.render(source: "", baseURL: nil)
    for hook in ["window.__mrFind", "window.__mrFindStep", "window.__mrClear",
                 "window.__mrOutline", "mark.mr-find", "renderDiagrams",
                 "mermaid.initialize", "marked.setOptions", "mr-progress-fill",
                 "setupCodeCopy", ".mr-lightbox", "messageHandlers.mrScroll",
                 "messageHandlers.mrKey"] {
        t.check(page.contains(hook), "模板钩子存在：\(hook)")
    }

    t.begin("MarkdownRenderer.render（阅读状态注入）")
    let restored = MarkdownRenderer.render(source: "x", baseURL: nil,
                                           initialScroll: 321, pageKey: "42")
    t.check(restored.contains("window.__mrInitialScroll = 321.0"), "初始滚动位置注入")
    t.check(restored.contains("window.__mrPageKey = \"42\""), "页面令牌注入")
    let clamped = MarkdownRenderer.render(source: "x", baseURL: nil,
                                          initialScroll: -3, pageKey: "")
    t.check(clamped.contains("window.__mrInitialScroll = 0.0"), "负值钳制为 0")

    t.begin("MarkdownRenderer.render（迭代 2 注入）")
    let themed = MarkdownRenderer.render(source: "x", baseURL: nil,
                                         frontmatter: "title: T",
                                         appearanceCSS: "body{font-size:18px}")
    t.check(themed.contains("window.__mrFrontmatter = \"title: T\""), "frontmatter 元数据注入")
    t.check(themed.contains("<style id=\"mr-appearance\">body{font-size:18px}</style>"),
            "排版 CSS 注入占位符")
    let noMeta = MarkdownRenderer.render(source: "x", baseURL: nil)
    t.check(noMeta.contains("window.__mrFrontmatter = null"), "无元数据注入 null")
    t.check(noMeta.contains("mr-frontmatter"), "元信息卡片样式存在")
}