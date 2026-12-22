import XCTest
@testable import MarkReaderCore

/// Obsidian 的嵌入：`![[图片.png]]`、`![[图片.png|300]]`、`![[另一篇笔记]]`
final class EmbedTests: XCTestCase {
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

    func testImageEmbedWithAndWithoutArgument() {
        XCTAssertEqual(inlines("![[图片.png]]"), [.embed(target: "图片.png", argument: nil)])
        XCTAssertEqual(inlines("![[图片.png|300]]"), [.embed(target: "图片.png", argument: "300")])
        XCTAssertEqual(inlines("![[图片.png|300x200]]"), [.embed(target: "图片.png", argument: "300x200")])
        // 写了 `|` 但参数是空的，和不写一样
        XCTAssertEqual(inlines("![[图片.png|]]"), [.embed(target: "图片.png", argument: nil)])
        XCTAssertEqual(inlines("![[图片.png| ]]"), [.embed(target: "图片.png", argument: nil)])
        XCTAssertEqual(inlines("![[ 图片.png | 300 ]]"), [.embed(target: "图片.png", argument: "300")])
    }

    func testNoteEmbed() {
        XCTAssertEqual(inlines("![[另一篇笔记]]"), [.embed(target: "另一篇笔记", argument: nil)])
        XCTAssertEqual(inlines("![[笔记#标题]]"), [.embed(target: "笔记#标题", argument: nil)])
        XCTAssertEqual(inlines("![[文件夹/图片.jpg]]"), [.embed(target: "文件夹/图片.jpg", argument: nil)])
    }

    func testEmbedInsideTextAndOtherBlocks() {
        XCTAssertEqual(inlines("前 ![[图片.png]] 后"), [.text("前 "), .embed(target: "图片.png", argument: nil), .text(" 后")])
        XCTAssertEqual(parse("- ![[图片.png]]\n").blocks, [.list(.unordered, tight: true, items: [
            ListItem(checkbox: nil, blocks: [.paragraph([.embed(target: "图片.png", argument: nil)])]),
        ])])
        XCTAssertEqual(parse("# ![[图片.png]]\n").blocks, [
            .heading(level: 1, id: "图片", inlines: [.embed(target: "图片.png", argument: nil)]),
        ])
        XCTAssertEqual(parse("![[图片.png]]\n").textUnits.map(\.text), ["图片"])
    }

    func testPlainTextIsTheTargetNameAndItCountsAsAnImage() {
        XCTAssertEqual(InlineNode.embed(target: "附件/架构 图.png", argument: nil).plainText, "架构 图")
        XCTAssertEqual(InlineNode.embed(target: "archive.tar.gz", argument: nil).plainText, "archive.tar")
        XCTAssertEqual(InlineNode.embed(target: ".hidden", argument: nil).plainText, ".hidden")
        XCTAssertEqual(InlineNode.embed(target: "笔记#标题", argument: nil).plainText, "笔记#标题")
        XCTAssertEqual(InlineNode.embed(target: "#标题", argument: nil).plainText, "#标题")
        XCTAssertTrue(InlineNode.embed(target: "a.png", argument: nil).containsImage)
        XCTAssertTrue(inlines("文字 ![[a.png]]").containsImage)
    }

    func testSoftBreakNextToAnEmbedKeepsTheSpace() {
        XCTAssertEqual(inlines("前 ![[图.png]]\n后"), [.text("前 "), .embed(target: "图.png", argument: nil), .text(" 后")])
    }

    // MARK: 不认的情况

    func testCodeSpansKeepEmbedsLiteral() {
        XCTAssertEqual(inlines("`![[图片.png]]`"), [.code("![[图片.png]]")])
    }

    func testEscapedFormsStayLiteral() {
        // `!` 被转义：是「!」加一个双链
        XCTAssertEqual(inlines("\\![[图片.png]]"), [.text("!"), .wikilink(target: "图片.png", children: [])])
        // 括号被转义：整个照原文显示
        XCTAssertEqual(inlines("!\\[\\[图片.png]]"), [.text("![[图片.png]]")])
    }

    func testBangRightBeforeTheBracketsBelongsToTheEmbed() {
        // 紧挨着 `[[` 的 `!` 属于嵌入，再前面的字符不管是什么都不算，和 Obsidian 一致
        XCTAssertEqual(inlines("!![[图片.png]]"), [.text("!"), .embed(target: "图片.png", argument: nil)])
        XCTAssertEqual(inlines("什么![[图片.png]]"), [.text("什么"), .embed(target: "图片.png", argument: nil)])
    }

    func testEmbedMayNotSpanNodesOrHoldBrackets() {
        XCTAssertEqual(inlines("![[图片 **粗体** ]]"), [.text("![[图片 "), .strong([.text("粗体")]), .text(" ]]")])
        XCTAssertEqual(inlines("![[图片[1].png]]"), [.text("![[图片[1].png]]")])
        XCTAssertEqual(inlines("![[图片.png"), [.text("![[图片.png")])
        XCTAssertEqual(inlines("![[]]"), [.text("![[]]")])
        XCTAssertEqual(inlines("![[图片.png\n下一行]]"), [.text("![[图片.png 下一行]]")])
    }
}
