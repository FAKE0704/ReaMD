import XCTest
@testable import MarkReaderCore

/// Obsidian 的双链：`[[笔记名]]`、`[[笔记名|显示文字]]`
final class WikilinkTests: XCTestCase {
    private func parse(_ source: String) -> ParsedDocument { MarkdownParser.parse(source) }

    /// 整篇只有一个段落时，取它的行内内容
    private func inlines(_ source: String) -> [InlineNode] {
        let blocks = parse(source).blocks
        guard blocks.count == 1, case .paragraph(let nodes) = blocks[0] else {
            XCTFail("应是单个段落: \(blocks)")
            return []
        }
        return nodes
    }

    // MARK: 基本写法

    func testPlainLinkAndAlias() {
        XCTAssertEqual(inlines("[[双链]]"), [.wikilink(target: "双链", children: [])])
        XCTAssertEqual(inlines("[[双链|显示文字]]"), [.wikilink(target: "双链", children: [.text("显示文字")])])
    }

    func testTargetIsKeptAsTyped() {
        XCTAssertEqual(inlines("[[文件夹/子目录/笔记.md]]"), [.wikilink(target: "文件夹/子目录/笔记.md", children: [])])
        XCTAssertEqual(inlines("[[笔记#标题]]"), [.wikilink(target: "笔记#标题", children: [])])
        XCTAssertEqual(inlines("[[#标题]]"), [.wikilink(target: "#标题", children: [])])
        XCTAssertEqual(inlines("[[%E7%AC%94%E8%AE%B0]]"), [.wikilink(target: "%E7%AC%94%E8%AE%B0", children: [])])
    }

    func testSurroundingWhitespaceIsTrimmed() {
        XCTAssertEqual(inlines("[[ 笔记 | 显示 ]]"), [.wikilink(target: "笔记", children: [.text("显示")])])
        XCTAssertEqual(inlines("[[笔记| ]]"), [.wikilink(target: "笔记", children: [])])
    }

    func testSeveralLinksAndTextAround() {
        XCTAssertEqual(inlines("参见[[甲]]和[[乙|乙的别名]]。"), [
            .text("参见"), .wikilink(target: "甲", children: []), .text("和"),
            .wikilink(target: "乙", children: [.text("乙的别名")]), .text("。"),
        ])
        XCTAssertEqual(inlines("[[甲]][[乙]]"), [.wikilink(target: "甲", children: []), .wikilink(target: "乙", children: [])])
    }

    // MARK: 格式

    func testLinkInsideEmphasisAndFormattedAlias() {
        XCTAssertEqual(inlines("*参见[[笔记]]*"), [.emphasis([.text("参见"), .wikilink(target: "笔记", children: [])])])
        // 引擎把 `[[笔记|**粗体** 别名]]` 切成文字、粗体、文字三段，显示文字照常带着格式
        XCTAssertEqual(inlines("[[笔记|**粗体** 别名]]"), [
            .wikilink(target: "笔记", children: [.strong([.text("粗体")]), .text(" 别名")]),
        ])
        XCTAssertEqual(inlines("[[笔记|*斜体*]]"), [.wikilink(target: "笔记", children: [.emphasis([.text("斜体")])])])
        XCTAssertEqual(inlines("[[笔记|**粗体**]]"), [.wikilink(target: "笔记", children: [.strong([.text("粗体")])])])
    }

    func testFormattingInTheTargetStaysText() {
        XCTAssertEqual(inlines("[[**粗体**|别名]]"), [.text("[["), .strong([.text("粗体")]), .text("|别名]]")])
    }

    func testSoftBreakNextToALinkFollowsTheVisibleText() {
        // 显示文字的末尾和下一行开头都是中文，不留空格
        XCTAssertEqual(inlines("[[笔记|别名]]\n中文"), [.wikilink(target: "笔记", children: [.text("别名")]), .text("中文")])
        XCTAssertEqual(inlines("中文\n[[笔记|别名]]"), [.text("中文"), .wikilink(target: "笔记", children: [.text("别名")])])
    }

    // MARK: 各类块里

    func testLinksInHeadingsListsQuotesAndTables() {
        // 不写显示文字的双链，纯文本就是目标：标题的锚点按读者看到的文字「标题 笔记」算
        XCTAssertEqual(parse("# 标题 [[笔记]]\n").blocks, [
            .heading(level: 1, id: "标题-笔记", inlines: [.text("标题 "), .wikilink(target: "笔记", children: [])]),
        ])
        // 表格里的竖线要写成 `\|`，引擎去掉反斜杠后和普通的双链一样
        let document = parse("- [[笔记]]\n\n> 引用里 [[笔记|别名]]\n\n| 列 |\n| --- |\n| [[笔记 \\| 别名]] 和 a \\| b |")
        XCTAssertEqual(document.blocks[0], .list(.unordered, tight: true, items: [
            ListItem(checkbox: nil, blocks: [.paragraph([.wikilink(target: "笔记", children: [])])]),
        ]))
        XCTAssertEqual(document.blocks[1], .quote([.paragraph([
            .text("引用里 "), .wikilink(target: "笔记", children: [.text("别名")]),
        ])]))
        guard case .table(let table) = document.blocks[2] else { return XCTFail("应是表格: \(document.blocks[2])") }
        XCTAssertEqual(table.body, [[[.wikilink(target: "笔记", children: [.text("别名")]), .text(" 和 a | b")]]])
    }

    // MARK: 不认的情况

    func testCodeSpansKeepLinksLiteral() {
        XCTAssertEqual(inlines("`[[笔记]]`"), [.code("[[笔记]]")])
        XCTAssertEqual(parse("```\n[[笔记]]\n```\n").blocks, [.code(language: nil, code: "[[笔记]]")])
    }

    func testEmbedIsNotAWikilink() {
        // `![[x.png]]` 是嵌入，不是「!」加双链（嵌入的细节见 EmbedTests）
        XCTAssertEqual(inlines("![[图片.png]]"), [.embed(target: "图片.png", argument: nil)])
        XCTAssertEqual(inlines("![[图片.png]] 和 [[笔记]]"), [
            .embed(target: "图片.png", argument: nil), .text(" 和 "), .wikilink(target: "笔记", children: []),
        ])
    }

    func testEscapedOpeningBracketStaysText() {
        XCTAssertEqual(inlines("\\[[笔记]]"), [.text("[[笔记]]")])
        // 前面有文字时引擎把它们并成一个文字节点，得回源文件才看得出转义
        XCTAssertEqual(inlines("参见\\[[笔记]]。"), [.text("参见[[笔记]]。")])
        XCTAssertEqual(inlines("x\\[[笔记]]"), [.text("x[[笔记]]")])
        XCTAssertEqual(inlines("\\[[笔记|别名]]"), [.text("[[笔记|别名]]")])
        // `\\` 是转义出来的反斜杠，后面的 `[[` 没有转义
        XCTAssertEqual(inlines("\\\\[[笔记]]"), [.text("\\"), .wikilink(target: "笔记", children: [])])
    }

    func testEntityBeforeALinkDoesNotHideIt() {
        XCTAssertEqual(inlines("Tom &amp; Jerry [[笔记]]"), [.text("Tom & Jerry "), .wikilink(target: "笔记", children: [])])
        XCTAssertEqual(inlines("&amp;\\[[笔记]]"), [.text("&[[笔记]]")])
    }

    func testUnclosedOrNestedBracketsStayText() {
        XCTAssertEqual(inlines("[[笔记"), [.text("[[笔记")])
        XCTAssertEqual(inlines("[[a[b]]"), [.text("[[a[b]]")])
        XCTAssertEqual(inlines("[[a]b]]"), [.text("[[a]b]]")])
        XCTAssertEqual(inlines("[[]]"), [.text("[[]]")])
        XCTAssertEqual(inlines("[[ ]]"), [.text("[[ ]]")])
        XCTAssertEqual(inlines("[[|别名]]"), [.text("[[|别名]]")])
        // 括号里嵌了 `[[`：外层不成，内层照常认
        XCTAssertEqual(inlines("[[a[[乙]]"), [.text("[[a"), .wikilink(target: "乙", children: [])])
    }

    func testSoftBreakInsideBracketsStaysText() {
        XCTAssertEqual(inlines("[[笔记\n别名]]"), [.text("[[笔记别名]]")])
        XCTAssertEqual(inlines("[[笔记|\n别名]]"), [.text("[[笔记| 别名]]")])
        // 换行在格式节点里面，不算括号里的换行：显示文字照常带着格式
        XCTAssertEqual(inlines("[[笔记|**粗体\n别名**]]"), [.wikilink(target: "笔记", children: [.strong([.text("粗体别名")])])])
    }
}
