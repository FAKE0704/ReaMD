import XCTest
@testable import MarkReaderCore

/// 双链的目标怎么在库里找到笔记。传进来的目标是 `[[…]]` 里 `|` 前面的那一部分，解析器已经把括号去掉了。
final class VaultIndexTests: XCTestCase {
    private let index = VaultIndex(files: [
        "首页.md", "长文.md", "日记/2026-12-17.md", "日记/2026-12-18.md",
        "项目/ReaMD/定位与功能地图.md", "项目/ReaMD/需求验证.md", "项目/ReaMD/日记/2026-12-17.md",
        "项目/读书/卡片盒笔记法.md", "参考/Notes.md", "参考/100%有效#3.md", "参考/带 空格 的笔记.md",
        "归档/2026-12-17.md", "归档/旧/长文.md",
        "attachments/paste-abc123.png", "日记/截图.png", "归档/旧/截图.png", "参考/流程图.SVG", "首页.json",
    ])

    private func note(_ path: String) -> VaultNote { VaultNote(path: path) }

    /// `raw` 这个目标从 `from` 这篇笔记里点出去，落到哪篇笔记、哪个标题
    private func resolve(_ raw: String, from path: String) -> VaultIndex.Link? {
        index.resolve(raw, from: note(path))
    }

    private func path(_ raw: String, from: String) -> String? {
        resolve(raw, from: from)?.note.path
    }

    // MARK: 只写名字

    func testNameIsFoundAnywhereInTheVault() {
        XCTAssertEqual(path("卡片盒笔记法", from: "首页.md"), "项目/读书/卡片盒笔记法.md")
        XCTAssertEqual(path("日记/2026-12-18", from: "首页.md"), "日记/2026-12-18.md")
    }

    func testSameFolderWinsOverTheRestOfTheVault() {
        // `2026-12-17` 有两篇：日记里一篇、归档里一篇。从日记里点，去日记里的那篇
        XCTAssertEqual(path("2026-12-17", from: "日记/2026-12-18.md"), "日记/2026-12-17.md")
        XCTAssertEqual(path("2026-12-17", from: "归档/旧/长文.md"), "归档/2026-12-17.md")
    }

    func testAmbiguousNameTakesTheShortestPathThenTheFirstByName() {
        XCTAssertEqual(path("长文", from: "首页.md"), "长文.md", "层级浅的在前")
        XCTAssertEqual(path("2026-12-17", from: "首页.md"), "归档/2026-12-17.md", "同层按名字排")
    }

    func testExtensionMayBeWrittenOut() {
        XCTAssertEqual(path("卡片盒笔记法.md", from: "首页.md"), "项目/读书/卡片盒笔记法.md")
        XCTAssertEqual(path("卡片盒笔记法.markdown", from: "首页.md"), "项目/读书/卡片盒笔记法.md")
    }

    func testLetterCaseAndPercentEscapesDoNotMatter() {
        XCTAssertEqual(path("notes", from: "首页.md"), "参考/Notes.md")
        XCTAssertEqual(path("带%20空格%20的笔记", from: "首页.md"), "参考/带 空格 的笔记.md")
    }

    // MARK: 写了路径

    func testPathIsTriedAgainstTheCurrentFolderThenTheVaultRoot() {
        XCTAssertEqual(path("日记/2026-12-18", from: "首页.md"), "日记/2026-12-18.md")
        XCTAssertEqual(path("日记/2026-12-17", from: "项目/ReaMD/需求验证.md"), "项目/ReaMD/日记/2026-12-17.md",
                       "当前文件夹里有同名路径就用它")
        XCTAssertEqual(path("../读书/卡片盒笔记法", from: "项目/ReaMD/需求验证.md"), "项目/读书/卡片盒笔记法.md")
        XCTAssertEqual(path("./定位与功能地图", from: "项目/ReaMD/需求验证.md"), "项目/ReaMD/定位与功能地图.md")
        XCTAssertEqual(path("/日记/2026-12-18", from: "项目/ReaMD/需求验证.md"), "日记/2026-12-18.md", "以 / 开头只按库根目录")
    }

    func testPathThatLeavesTheVaultOrMissesIsNotFound() {
        XCTAssertNil(path("../../x", from: "日记/2026-12-18.md"))
        XCTAssertNil(path("读书/卡片盒笔记法", from: "项目/ReaMD/需求验证.md"),
                     "这个路径既不在当前文件夹下，也不在库根目录下")
    }

    // MARK: 标题、块、自身

    func testHeadingAndBlockReferences() {
        let link = resolve("日记/2026-12-17#遗留", from: "首页.md")
        XCTAssertEqual(link?.note.path, "日记/2026-12-17.md")
        XCTAssertEqual(link?.heading, "遗留")
        XCTAssertEqual(link?.label, "日记/2026-12-17 > 遗留")

        let block = resolve("卡片盒笔记法#^abc123", from: "首页.md")
        XCTAssertEqual(block?.note.path, "项目/读书/卡片盒笔记法.md")
        XCTAssertNil(block?.heading, "块编号不定位")
    }

    func testLinkToAHeadingOfTheCurrentNote() {
        let link = resolve("#常用入口", from: "首页.md")
        XCTAssertEqual(link?.note.path, "首页.md")
        XCTAssertEqual(link?.heading, "常用入口")
        XCTAssertEqual(link?.label, "常用入口")
    }

    func testLabelFollowsWhatWasWritten() {
        XCTAssertEqual(resolve("卡片盒笔记法", from: "首页.md")?.label, "卡片盒笔记法")
        XCTAssertEqual(resolve("日记/2026-12-18", from: "首页.md")?.label, "日记/2026-12-18")
        XCTAssertEqual(resolve("卡片盒笔记法.md", from: "首页.md")?.label, "卡片盒笔记法", "名字上带的扩展名不显示")
    }

    // MARK: 文件名里带 #

    func testNameContainingHashIsAFileFirst() {
        let link = resolve("100%有效#3", from: "参考/Notes.md")
        XCTAssertEqual(link?.note.path, "参考/100%有效#3.md")
        XCTAssertNil(link?.heading)
        XCTAssertEqual(link?.label, "100%有效#3")
        // 只写名字时别的文件夹里也能找到
        XCTAssertEqual(resolve("100%有效#3", from: "首页.md")?.note.path, "参考/100%有效#3.md")
    }

    func testNameWithHashFallsBackToAHeadingWhenNoSuchNoteExists() {
        // 没有「长文#简介」这篇笔记，就当「长文」的「简介」标题
        let link = resolve("长文#简介", from: "首页.md")
        XCTAssertEqual(link?.note.path, "长文.md")
        XCTAssertEqual(link?.heading, "简介")
    }

    // MARK: 找不到

    func testMissingTargetIsNotFound() {
        XCTAssertNil(path("不存在的笔记", from: "首页.md"))
        XCTAssertNil(path("日记/不存在#标题", from: "首页.md"))
    }

    func testContainsChecksAPathOnly() {
        XCTAssertTrue(index.contains("首页"))
        XCTAssertTrue(index.contains("日记/2026-12-17.md"))
        XCTAssertFalse(index.contains("2026-12-17"), "不是路径就不认")
        XCTAssertFalse(index.contains("不存在.md"))
    }

    // MARK: 别名

    private var withAliases: VaultIndex {
        VaultIndex(files: [
            "首页.md", "长文.md", "参考/Notes.md", "日记/2026-12-17.md", "归档/2026-12-17.md",
        ], aliases: ["home": ["首页.md"], "入口": ["长文.md"], "notes": ["长文.md"], "昨天": ["日记/2026-12-17.md"],
                     "幽灵": ["不存在.md"]])
    }

    func testAliasResolvesToTheNoteThatDeclaresIt() {
        let index = withAliases
        XCTAssertEqual(index.resolve("Home", from: note("参考/Notes.md"))?.note.path, "首页.md")
        XCTAssertEqual(index.resolve("home", from: note("长文.md"))?.note.path, "首页.md", "别名不分大小写")
        XCTAssertEqual(index.resolve("Home", from: note("长文.md"))?.label, "Home", "显示的文字照原样")
        XCTAssertEqual(index.resolve("入口", from: note("首页.md"))?.note.path, "长文.md")
        // 同名笔记有好几篇时，别名指哪篇就是哪篇
        XCTAssertEqual(index.resolve("昨天", from: note("首页.md"))?.note.path, "日记/2026-12-17.md")
    }

    func testRealNameWinsOverAnAlias() {
        XCTAssertEqual(withAliases.resolve("notes", from: note("首页.md"))?.note.path, "参考/Notes.md")
        XCTAssertNil(withAliases.resolve("幽灵", from: note("首页.md")), "别名指向的笔记不在库里就不认")
    }

    // MARK: 附件

    func testAssetIsFoundRelativeToTheNoteThenByFileName() {
        XCTAssertEqual(index.asset("paste-abc123.png", in: ""), "attachments/paste-abc123.png", "只写文件名，全库找同名")
        XCTAssertEqual(index.asset("截图.png", in: "日记"), "日记/截图.png", "当前文件夹里有就用它")
        XCTAssertEqual(index.asset("截图.png", in: "参考"), "日记/截图.png", "当前文件夹没有：同名里取路径最短的")
        XCTAssertEqual(index.asset("截图.png", in: "归档/旧"), "归档/旧/截图.png")
        XCTAssertEqual(index.asset("旧/截图.png", in: "归档"), "归档/旧/截图.png", "写了路径先按当前文件夹接")
        XCTAssertEqual(index.asset("/attachments/paste-abc123.png", in: "日记"), "attachments/paste-abc123.png")
        XCTAssertEqual(index.asset("流程图.svg", in: ""), "参考/流程图.SVG", "大小写不敏感")
        XCTAssertEqual(index.asset("截图.png#标题", in: "日记"), "日记/截图.png")
    }

    func testAssetMisses() {
        XCTAssertNil(index.asset("不存在.png", in: ""))
        XCTAssertNil(index.asset("首页", in: ""), "不补扩展名")
        XCTAssertNil(index.asset("参考/首页.json", in: ""), "写了路径但路径不对就不按文件名找")
        XCTAssertNil(index.asset("", in: ""))
    }

    func testNoteLinksIgnoreFilesThatAreNotNotes() {
        XCTAssertNil(path("paste-abc123", from: "首页.md"))
        XCTAssertNil(path("首页.json", from: "首页.md"))
    }

    // MARK: Markdown 写法的链接

    /// `[文字](目标)` 括号里的目标从 `from` 这篇笔记点出去，指到哪篇笔记、哪个标题
    private func note(_ destination: String, from path: String) -> (note: String, heading: String?)? {
        guard case .note(let link) = index.markdownLink(destination, from: note(path)) else { return nil }
        return (link.note.path, link.heading)
    }

    func testMarkdownLinkFindsTheNoteByAnyWikilinkSpelling() {
        // Obsidian 的三种新链接格式：最短路径、库里的路径、相对路径；`.md` 带不带都行
        for destination in ["卡片盒笔记法.md", "卡片盒笔记法.markdown", "卡片盒笔记法", "NOTES.MD"] {
            XCTAssertEqual(note(destination, from: "首页.md")?.note,
                           destination.hasPrefix("NOTES") ? "参考/Notes.md" : "项目/读书/卡片盒笔记法.md", destination)
        }
        XCTAssertEqual(note("项目/读书/卡片盒笔记法.md", from: "首页.md")?.note, "项目/读书/卡片盒笔记法.md")
        XCTAssertEqual(note("/项目/读书/卡片盒笔记法.md", from: "首页.md")?.note, "项目/读书/卡片盒笔记法.md", "以 / 开头只按库根目录")
        XCTAssertEqual(note("../读书/卡片盒笔记法.md", from: "项目/ReaMD/需求验证.md")?.note, "项目/读书/卡片盒笔记法.md")
        XCTAssertEqual(note("日记/2026-12-17.md", from: "项目/ReaMD/需求验证.md")?.note, "项目/ReaMD/日记/2026-12-17.md",
                       "当前文件夹里有同名的路径就用它，和双链一样")
    }

    func testMarkdownLinkDecodesWhatWasPercentEncoded() {
        // Obsidian 写这种链接时空格是 %20，中文也常被整段编成 %E…
        XCTAssertEqual(note("带%20空格%20的笔记.md", from: "首页.md")?.note, "参考/带 空格 的笔记.md")
        XCTAssertEqual(note("%E5%8D%A1%E7%89%87%E7%9B%92%E7%AC%94%E8%AE%B0%E6%B3%95.md", from: "首页.md")?.note, "项目/读书/卡片盒笔记法.md")
        let heading = note("%E5%8D%A1%E7%89%87%E7%9B%92%E7%AC%94%E8%AE%B0%E6%B3%95.md#%E7%AC%AC%205%20%E8%8A%82", from: "首页.md")
        XCTAssertEqual(heading?.note, "项目/读书/卡片盒笔记法.md")
        XCTAssertEqual(heading?.heading, "第 5 节", "标题里的编码也还原")
    }

    func testMarkdownLinkWithAHeadingOrABlock() {
        let link = note("日记/2026-12-17.md#遗留", from: "首页.md")
        XCTAssertEqual(link?.note, "日记/2026-12-17.md")
        XCTAssertEqual(link?.heading, "遗留")
        // 块编号不定位，当没写
        XCTAssertEqual(note("卡片盒笔记法.md#^abc123", from: "首页.md")?.heading, nil)
        // 指向当前这篇里的标题
        let within = note("首页.md#常用入口", from: "首页.md")
        XCTAssertEqual(within?.note, "首页.md")
        XCTAssertEqual(within?.heading, "常用入口")
    }

    func testMarkdownLinkToAFileWithHashInTheName() {
        XCTAssertEqual(note("100%有效#3.md", from: "参考/Notes.md")?.note, "参考/100%有效#3.md", "先整串当文件名")
        XCTAssertEqual(note("100%25有效%233.md", from: "参考/Notes.md")?.note, "参考/100%有效#3.md", "文件名里的 # 编成了 %23")
        let withHeading = note("100%25有效%233.md#引言", from: "参考/Notes.md")
        XCTAssertEqual(withHeading?.note, "参考/100%有效#3.md")
        XCTAssertEqual(withHeading?.heading, "引言")
    }

    func testMarkdownLinkThatIsNotANote() {
        func kind(_ destination: String, from path: String = "首页.md") -> VaultIndex.LinkTarget {
            index.markdownLink(destination, from: note(path))
        }
        // 库里的附件：在，但不是笔记
        XCTAssertEqual(kind("attachments/paste-abc123.png"), .attachment)
        XCTAssertEqual(kind("paste-abc123.png"), .attachment, "只写文件名，全库找同名")
        XCTAssertEqual(kind("首页.json"), .attachment)
        // 库里没有
        XCTAssertEqual(kind("不存在.md"), .missing)
        XCTAssertEqual(kind("../../x.md", from: "日记/2026-12-18.md"), .missing, "越出了库根目录")
        XCTAssertEqual(kind("读书/卡片盒笔记法.md", from: "项目/ReaMD/需求验证.md"), .missing, "这个路径既不在当前文件夹下，也不在库根目录下")
    }

    func testMarkdownLinkThatIsNoneOfTheVaultsBusiness() {
        func kind(_ destination: String) -> VaultIndex.LinkTarget {
            index.markdownLink(destination, from: note("首页.md"))
        }
        for destination in ["https://example.com", "mailto:a@b.c", "obsidian://open?vault=v", "file:///tmp/x.md"] {
            XCTAssertEqual(kind(destination), .elsewhere, destination)
        }
        XCTAssertEqual(kind("#常用入口"), .elsewhere, "页内锚点照 CommonMark 的规矩")
        XCTAssertEqual(kind(""), .elsewhere)
    }

    // MARK: 目标的写法

    func testTargetSplitsPathHeadingAndBlock() {
        let plain = WikiTarget("日记/2026-12-17")
        XCTAssertEqual(plain.path, "日记/2026-12-17")
        XCTAssertNil(plain.heading)
        XCTAssertNil(plain.block)

        let heading = WikiTarget("  日记/2026-12-17#遗留  ")
        XCTAssertEqual(heading.path, "日记/2026-12-17")
        XCTAssertEqual(heading.heading, "遗留")
        XCTAssertEqual(heading.block, nil)

        let block = WikiTarget("卡片盒笔记法#^abc123")
        XCTAssertEqual(block.path, "卡片盒笔记法")
        XCTAssertEqual(block.heading, nil)
        XCTAssertEqual(block.block, "abc123")

        let decoded = WikiTarget("带%20空格")
        XCTAssertEqual(decoded.path, "带 空格")
        XCTAssertEqual(WikiTarget("100%有效").path, "100%有效", "不是百分号编码的照原样")

        // Markdown 写法的链接里，`#` 后面的编码也还原；双链里不还原
        XCTAssertEqual(WikiTarget(markdownLink: "卡片盒笔记法.md#%E7%AC%AC%205%20%E8%8A%82").heading, "第 5 节")
        XCTAssertEqual(WikiTarget(markdownLink: "卡片盒笔记法.md#^abc%20123").block, "abc 123")
        XCTAssertEqual(WikiTarget("卡片盒笔记法#第%205%20节").heading, "第%205%20节")
        XCTAssertEqual(WikiTarget(markdownLink: "卡片盒笔记法#第 5 节"), WikiTarget("卡片盒笔记法#第 5 节"), "没编码的两种写法一样")
    }

    func testTargetLabel() {
        XCTAssertEqual(WikiTarget("卡片盒笔记法").label, "卡片盒笔记法")
        XCTAssertEqual(WikiTarget("日记/2026-12-18").label, "日记/2026-12-18")
        XCTAssertEqual(WikiTarget("卡片盒笔记法#第 1 节").label, "卡片盒笔记法 > 第 1 节")
        XCTAssertEqual(WikiTarget("日记/2026-12-18#遗留").label, "日记/2026-12-18 > 遗留")
        XCTAssertEqual(WikiTarget("#常用入口").label, "常用入口")
    }
}
