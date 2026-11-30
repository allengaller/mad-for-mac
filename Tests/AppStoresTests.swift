import Foundation

func runAppStoresTests(_ t: TestRunner) {
    t.begin("ReadingPositionStore")
    let posSuite = "madreader-tests-pos-\(UUID().uuidString)"
    let posDefaults = UserDefaults(suiteName: posSuite)!
    defer { posDefaults.removePersistentDomain(forName: posSuite) }
    let positions = ReadingPositionStore(defaults: posDefaults)
    let docA = URL(fileURLWithPath: "/tmp/madreader-tests/a.md")
    let docB = URL(fileURLWithPath: "/tmp/madreader-tests/b.md")

    t.equal(positions.position(for: docA), 0, "未保存时返回 0")
    positions.save(1234, for: docA)
    t.equal(positions.position(for: docA), 1234, "保存后可读取")
    positions.save(5678, for: docA)
    t.equal(positions.position(for: docA), 5678, "重复保存覆盖")
    positions.save(-5, for: docA)
    positions.save(.nan, for: docA)
    t.equal(positions.position(for: docA), 5678, "负值与 NaN 被忽略")
    positions.save(42, for: docB)
    t.equal(positions.position(for: docB), 42, "不同文件互不影响")

    t.begin("RecentFilesStore")
    let fm = FileManager.default
    let dir = makeTemporaryDirectory()
    defer { try? fm.removeItem(at: dir) }
    func makeFile(_ name: String) -> URL {
        let url = dir.appendingPathComponent(name)
        _ = fm.createFile(atPath: url.path, contents: Data())
        return url
    }
    let recentSuite = "madreader-tests-recent-\(UUID().uuidString)"
    let recentDefaults = UserDefaults(suiteName: recentSuite)!
    defer { recentDefaults.removePersistentDomain(forName: recentSuite) }
    let recents = RecentFilesStore(defaults: recentDefaults)

    t.equal(recents.recentURLs().count, 0, "初始为空")
    let a = makeFile("a.md")
    let b = makeFile("b.md")
    recents.recordOpen(a)
    recents.recordOpen(b)
    recents.recordOpen(a)
    t.equal(recents.recentURLs().map(\.lastPathComponent), ["a.md", "b.md"],
            "去重置顶，最近优先")
    try? fm.removeItem(at: b)
    t.equal(recents.recentURLs().map(\.lastPathComponent), ["a.md"],
            "过滤已删除的文件")

    for i in 0..<10 {
        recents.recordOpen(makeFile("cap-\(i).md"))
    }
    let capped = recents.recentURLs()
    t.equal(capped.count, 8, "最多保留 8 条")
    t.equal(capped.first?.lastPathComponent, "cap-9.md", "新记录在最前")
}