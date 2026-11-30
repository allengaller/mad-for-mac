import Foundation

func runBookmarkStoreTests(_ t: TestRunner) {
    t.begin("BookmarkStore")
    let store = BookmarkStore.shared
    t.check(store.resolve(Data([0xDE, 0xAD, 0xBE, 0xEF])) == nil, "损坏数据解析返回 nil")

    let dir = makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    guard let data = store.makeBookmark(for: dir) else {
        t.check(false, "为临时目录创建 security-scoped 书签")
        return
    }
    t.check(true, "为临时目录创建 security-scoped 书签")
    let resolved = store.resolve(data)
    t.check(resolved != nil, "书签可解析")
    t.check(resolved?.standardizedFileURL == dir.standardizedFileURL, "解析回同一目录")
}