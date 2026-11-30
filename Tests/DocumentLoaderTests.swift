import Foundation

func runDocumentLoaderTests(_ t: TestRunner) {
    t.begin("DocumentLoader.decode")
    t.equal(DocumentLoader.decode(Data("你好".utf8)), "你好", "UTF-8")
    t.equal(DocumentLoader.decode(Data([0xEF, 0xBB, 0xBF]) + Data("你好".utf8)), "你好",
            "UTF-8 BOM 去除")
    t.equal(DocumentLoader.decode(Data([0xD6, 0xD0, 0xCE, 0xC4])), "中文", "GB18030（GBK）")
    t.equal(DocumentLoader.decode(Data([0xFF, 0xFE, 0x2D, 0x4E, 0x87, 0x65])), "中文",
            "UTF-16LE BOM")
    t.equal(DocumentLoader.decode(Data([0xFE, 0xFF, 0x4E, 0x2D, 0x65, 0x87])), "中文",
            "UTF-16BE BOM")
    t.equal(DocumentLoader.decode(Data()), "", "空文件")
    t.equal(DocumentLoader.decode(Data([0xFF, 0x41])), "ÿA", "无法识别时 Latin-1 兜底")

    t.begin("DocumentLoader.loadSource")
    let dir = makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let gbk = dir.appendingPathComponent("gbk.md")
    try! Data([0xD6, 0xD0, 0xCE, 0xC4]).write(to: gbk)
    t.equal(DocumentLoader.loadSource(at: gbk), "中文", "GBK 文件端到端")
    t.equal(DocumentLoader.loadSource(at: dir.appendingPathComponent("missing.md")),
            DocumentLoader.unreadablePlaceholder, "缺失文件返回占位文案")
}