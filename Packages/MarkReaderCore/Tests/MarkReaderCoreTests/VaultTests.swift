import XCTest
@testable import MarkReaderCore

/// 库里的笔记：路径、扫描、文件树、阅读记录。
/// 排序只断言各种语言区域下都成立的次序：数字按数值、拉丁字母在前、汉字在后；汉字之间各个区域排法不同，只比集合。
final class VaultTests: XCTestCase {
    private var vault: URL!

    override func setUpWithError() throws {
        vault = FileManager.default.temporaryDirectory.appendingPathComponent("vault-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: vault, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: vault)
    }

    private func write(_ path: String, _ text: String = "# 标题\n\n正文\n") throws {
        let url = vault.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    private func paths(_ notes: [VaultNote]) -> [String] { notes.map(\.path) }

    // MARK: 笔记

    func testNoteNameAndFolder() {
        XCTAssertEqual(VaultNote(path: "日记/2026-12-18.md").name, "2026-12-18")
        XCTAssertEqual(VaultNote(path: "日记/2026-12-18.md").folder, "日记")
        XCTAssertNil(VaultNote(path: "首页.md").folder)
        XCTAssertEqual(VaultNote(path: "项目/读书/卡片盒笔记法.md").folder, "项目/读书")
        // 文件名里带点：只去掉最后一个扩展名
        XCTAssertEqual(VaultNote(path: "笔记/a.b.md").name, "a.b")
        let root = URL(fileURLWithPath: "/vaults/work")
        XCTAssertEqual(VaultNote(path: "日记/今天.md").url(in: root).path, "/vaults/work/日记/今天.md")
    }

    func testNoteIDComesFromPath() {
        let first = VaultNote(path: "日记/2026-12-18.md")
        XCTAssertEqual(first.id, VaultNote(path: "日记/2026-12-18.md").id, "同一条路径每次算出的 id 要一样，进度才认得出来")
        XCTAssertNotEqual(first.id, VaultNote(path: "日记/2026-12-17.md").id)
        XCTAssertNotEqual(first.id, VaultNote(path: "2026-12-18.md").id, "不同文件夹里的同名笔记是两篇")
    }

    // MARK: 扫描

    func testScannerListsEveryMarkdownExtensionAndNothingElse() throws {
        try write("a.md")
        try write("b.markdown")
        try write("c.MD")
        try write("附表.txt")
        try write("图片.png")
        try write("无扩展名")

        XCTAssertEqual(paths(try VaultScanner.notes(in: vault)), ["a.md", "b.markdown", "c.MD"])
    }

    func testScannerSortsByPathWithNumbersByValue() throws {
        try write("notes/b.md")
        try write("notes/a.md")
        try write("readme.md")
        try write("docs/10.md")
        try write("docs/9.md")

        XCTAssertEqual(paths(try VaultScanner.notes(in: vault)), ["docs/9.md", "docs/10.md", "notes/a.md", "notes/b.md", "readme.md"])
    }

    func testScannerSkipsHiddenFilesAndFolders() throws {
        try write("首页.md")
        try write(".obsidian/plugins/note.md")
        try write(".trash/旧笔记.md")
        try write("日记/.草稿.md")
        try write("日记/2026-12-18.md")

        XCTAssertEqual(paths(try VaultScanner.notes(in: vault)), ["日记/2026-12-18.md", "首页.md"])
    }

    func testScannerDoesNotDescendIntoSymlinkedFolders() throws {
        try write("日记/2026-12-18.md")
        try write("备份/旧/2026-12-18.md")
        try FileManager.default.createSymbolicLink(at: vault.appendingPathComponent("日记/快捷方式"),
                                                   withDestinationURL: vault.appendingPathComponent("备份"))

        XCTAssertEqual(paths(try VaultScanner.notes(in: vault)), ["备份/旧/2026-12-18.md", "日记/2026-12-18.md"])
    }

    func testScannerPathIsRelativeEvenWhenTheFolderPathRunsThroughASymlink() throws {
        try write("真实/日记/2026-12-18.md")
        try FileManager.default.createSymbolicLink(at: vault.appendingPathComponent("链接"), withDestinationURL: vault.appendingPathComponent("真实"))

        // 库根目录本身是真实的文件夹，只是去它的路上经过一个符号链接
        XCTAssertEqual(paths(try VaultScanner.notes(in: vault.appendingPathComponent("链接/日记"))), ["2026-12-18.md"])
    }

    func testScannerThrowsWhenFolderIsMissing() {
        XCTAssertThrowsError(try VaultScanner.notes(in: vault.appendingPathComponent("不存在")))
    }

    func testScannerCollectsAliasesFromFrontMatter() throws {
        try write("首页.md", "---\ntitle: 首页\naliases: [Home, 主页]\n---\n\n正文\n")
        try write("归档/旧.md", "---\nalias: 从前的名字\n---\n\n正文\n")
        try write("多行.md", "---\naliases:\n  - 第一个\n  - 第二个\n---\n\n正文\n")
        try write("没有信息头.md", "# 标题\n\n正文\n")
        let notes = try VaultScanner.notes(in: vault)

        XCTAssertEqual(VaultScanner.aliases(in: vault, notes: notes), [
            "Home": ["首页.md"], "主页": ["首页.md"], "从前的名字": ["归档/旧.md"], "第一个": ["多行.md"], "第二个": ["多行.md"],
        ])
    }

    func testScannerReadsOnlyTheHeadOfANoteForAliases() throws {
        // 很长的正文后面才出现 `---`，不应该被当成信息头的结尾；读的开头那一小段里没有，就没有信息头
        try write("长篇.md", "---\naliases: 开头的别名\n---\n\n" + String(repeating: "正文。", count: 20_000) + "\n---\naliases: 不该读到\n---\n")
        XCTAssertEqual(VaultScanner.aliases(in: vault, notes: try VaultScanner.notes(in: vault)), ["开头的别名": ["长篇.md"]])
    }

    // MARK: 文件树

    private func entry(_ path: String, in entries: [VaultEntry]) -> VaultEntry? {
        entries.first { $0.path == path }
    }

    private func names<S: Sequence>(_ entries: S) -> [String] where S.Element == VaultEntry { entries.map(\.name) }

    func testTreePutsFoldersFirstThenNotesAndNests() throws {
        try write("首页.md")
        try write("长文.md")
        try write("日记/2026-12-17.md")
        try write("日记/2026-12-18.md")
        try write("项目/ReaMD/需求验证.md")
        try write("项目/读书/卡片盒笔记法.md")
        try write("参考/Notes.md")
        let tree = VaultTree.make(from: try VaultScanner.notes(in: vault))

        XCTAssertTrue(tree.prefix(3).allSatisfy(\.isFolder), "文件夹在前")
        XCTAssertEqual(Set(names(tree.prefix(3))), ["参考", "日记", "项目"])
        XCTAssertTrue(tree.dropFirst(3).allSatisfy { !$0.isFolder }, "笔记在后")
        XCTAssertEqual(Set(names(tree.dropFirst(3))), ["长文", "首页"])
        XCTAssertEqual(names(entry("日记", in: tree)!.children!), ["2026-12-17", "2026-12-18"])
        XCTAssertEqual(names(entry("项目", in: tree)!.children!), ["ReaMD", "读书"])
        XCTAssertEqual(names(entry("项目/读书", in: entry("项目", in: tree)!.children!)!.children!), ["卡片盒笔记法"])
        XCTAssertEqual(entry("项目/读书", in: entry("项目", in: tree)!.children!)!.path, "项目/读书", "子文件夹的路径是整条路径")
        let diary = entry("日记", in: tree)!.children!
        XCTAssertEqual(entry("日记/2026-12-17.md", in: diary)!.path, "日记/2026-12-17.md", "笔记的路径是整条路径，能照它找到文件")
        XCTAssertNil(entry("日记/2026-12-17.md", in: diary)!.children, "笔记没有子项")
    }

    func testTreeSortsNumbersByValue() throws {
        try write("章/笔记 10.md")
        try write("章/笔记 2.md")
        try write("章/笔记 1.md")

        XCTAssertEqual(names(VaultTree.make(from: try VaultScanner.notes(in: vault))[0].children!), ["笔记 1", "笔记 2", "笔记 10"])
    }

    func testTreeIDsTellFoldersAndNotesApart() {
        let tree = VaultTree.make(from: [VaultNote(path: "参考/笔记.md"), VaultNote(path: "参考/笔记/另一篇.md")])
        let folder = entry("参考/笔记", in: tree[0].children!)!
        let note = entry("参考/笔记.md", in: tree[0].children!)!

        XCTAssertEqual(folder.id, "folder:参考/笔记")
        XCTAssertEqual(note.id, "note:参考/笔记.md")
    }

    func testTreeOfNoNotesIsEmpty() {
        XCTAssertEqual(VaultTree.make(from: []).count, 0)
    }

    // MARK: 阅读记录

    func testHistoryListsMostRecentFirst() {
        var history = ReadingHistory()
        XCTAssertTrue(history.recentNotes(in: "工作").isEmpty)
        let t0 = Date(timeIntervalSince1970: 1_000)
        history.record("日记/17.md", in: "工作", at: t0)
        history.record("日记/18.md", in: "工作", at: t0.addingTimeInterval(60))
        history.record("首页.md", in: "另一个库", at: t0.addingTimeInterval(120))

        XCTAssertEqual(history.recentNotes(in: "工作"), ["日记/18.md", "日记/17.md"])
        XCTAssertEqual(history.recentNotes(in: "另一个库"), ["首页.md"], "每个库各记各的")
        XCTAssertEqual(history.recentNotes(in: "工作", limit: 1), ["日记/18.md"])
    }

    func testHistoryRereadNoteMovesToFrontWithoutDuplicating() {
        var history = ReadingHistory()
        let t0 = Date(timeIntervalSince1970: 1_000)
        history.record("a.md", in: "v", at: t0)
        history.record("b.md", in: "v", at: t0.addingTimeInterval(1))
        history.record("a.md", in: "v", at: t0.addingTimeInterval(2))

        XCTAssertEqual(history.recentNotes(in: "v"), ["a.md", "b.md"])
    }

    func testHistoryKeepsOnlyTheMostRecentNotes() {
        var history = ReadingHistory()
        let total = ReadingHistory.limit + 5
        for i in 0..<total {
            history.record("笔记 \(i).md", in: "v", at: Date(timeIntervalSince1970: TimeInterval(i)))
        }
        let recent = history.recentNotes(in: "v")

        XCTAssertEqual(recent.count, ReadingHistory.limit)
        XCTAssertEqual(recent.first, "笔记 \(total - 1).md")
        XCTAssertEqual(recent.last, "笔记 5.md", "最久没读的先挤出去")
    }

    func testHistorySurvivesEncoding() throws {
        var history = ReadingHistory()
        history.record("日记/2026-12-18.md", in: "/vaults/work", at: Date(timeIntervalSince1970: 1_700_000_000))
        let decoded = try JSONDecoder().decode(ReadingHistory.self, from: JSONEncoder().encode(history))

        XCTAssertEqual(decoded, history)
        XCTAssertEqual(decoded.recentNotes(in: "/vaults/work"), ["日记/2026-12-18.md"])
    }
}
