import Foundation

func runIteration2Tests(_ t: TestRunner) {
    t.begin("FuzzyMatcher")
    t.equal(FuzzyMatcher.score(query: "", candidate: "anything"), 0, "空查询返回 0")
    t.check(FuzzyMatcher.score(query: "abc", candidate: "abc")!
             > FuzzyMatcher.score(query: "abc", candidate: "xxabcxx")!,
            "位置越靠前得分越高")
    t.check(FuzzyMatcher.score(query: "abc", candidate: "xxabcxx")!
             > FuzzyMatcher.score(query: "abc", candidate: "a-b-c")!,
            "子串优于子序列")
    t.check(FuzzyMatcher.score(query: "read", candidate: "README.md") != nil, "大小写不敏感")
    t.check(FuzzyMatcher.score(query: "md", candidate: "docs/guide.md") != nil,
            "子序列可跨路径分隔符")
    t.equal(FuzzyMatcher.score(query: "xyz", candidate: "abc"), nil, "不匹配返回 nil")

    t.begin("Frontmatter")
    t.equal(Frontmatter.split("# Hi"),
            Frontmatter.Split(metadata: nil, body: "# Hi"), "无 frontmatter 原样返回")
    let standard = Frontmatter.split("---\ntitle: A\ntags: [x]\n---\n# Body")
    t.equal(standard.metadata, "title: A\ntags: [x]", "提取元数据")
    t.equal(standard.body, "# Body", "正文不含 frontmatter")
    let emptyMeta = Frontmatter.split("---\n---\nbody")
    t.equal(emptyMeta.metadata, nil, "空 frontmatter 视为无元数据")
    t.equal(emptyMeta.body, "body", "空 frontmatter 后正文正确")
    let crlf = Frontmatter.split("---\r\ntitle: B\r\n---\r\nbody")
    t.equal(crlf.metadata, "title: B", "CRLF 换行识别")
    t.equal(crlf.body, "body", "CRLF 正文正确")
    let unclosed = Frontmatter.split("---\ntitle: C\nbody")
    t.equal(unclosed.metadata, nil, "缺少结束标记时放弃解析")
    t.equal(unclosed.body, "---\ntitle: C\nbody", "原文保留")
    let eofClose = Frontmatter.split("---\na: 1\n---")
    t.equal(eofClose.metadata, "a: 1", "结束标记位于 EOF 也可识别")
    t.equal(eofClose.body, "", "正文为空")

    t.begin("QuickOpenIndex")
    let fm = FileManager.default
    let root = makeTemporaryDirectory()
    defer { try? fm.removeItem(at: root) }
    func makePath(_ rel: String, isDirectory: Bool = false) {
        let url = root.appendingPathComponent(rel)
        if isDirectory {
            try! fm.createDirectory(at: url, withIntermediateDirectories: true)
        } else {
            try! fm.createDirectory(at: url.deletingLastPathComponent(),
                                    withIntermediateDirectories: true)
            _ = fm.createFile(atPath: url.path, contents: Data())
        }
    }
    makePath("README.md")
    makePath("sub/a.md")
    makePath("node_modules", isDirectory: true)
    makePath("node_modules/skip.md")
    makePath("notes.txt")
    makePath(".hidden.md")
    let entries = QuickOpenIndex.build(root: root)
    t.equal(entries.map(\.relativePath), ["README.md", "sub/a.md"],
            "只索引 markdown，跳过噪音目录与隐藏文件，路径相对根目录")

    t.begin("ReaderAppearance")
    let clamped = ReaderAppearance(fontSize: 99, pageWidth: 10, sepia: false).clamped
    t.equal(clamped.fontSize, ReaderAppearance.fontRange.upperBound, "字号上限钳制")
    t.equal(clamped.pageWidth, ReaderAppearance.widthRange.lowerBound, "版心下限钳制")
    t.equal(ReaderAppearance().adjustingFontSize(by: -100).fontSize,
            ReaderAppearance.fontRange.lowerBound, "调整字号钳制")
    let css = ReaderAppearance(fontSize: 18, pageWidth: 700, sepia: false).css
    t.check(css.contains("font-size:18px") && css.contains("max-width:700px"),
            "排版 CSS 注入值")
    t.check(!css.contains("--bg:"), "默认主题不覆写配色")
    t.check(ReaderAppearance(sepia: true).css.contains("--bg:#f5ecd7"), "米黄主题覆写配色")
    let suite = "madreader-tests-appearance-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let custom = ReaderAppearance(fontSize: 20, pageWidth: 900, sepia: true)
    custom.save(defaults: defaults)
    t.equal(ReaderAppearance.load(defaults: defaults), custom, "偏好 JSON 往返")
}