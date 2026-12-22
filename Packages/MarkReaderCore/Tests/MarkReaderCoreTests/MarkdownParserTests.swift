import XCTest
@testable import MarkReaderCore

/// 块级结构：标题、段落、代码、引用、列表、表格、HTML，以及源文件形态
final class MarkdownParserTests: XCTestCase {
    private func parse(_ source: String) -> ParsedDocument { MarkdownParser.parse(source) }

    /// 取出唯一的列表，顺便断言它确实是一个列表
    private func list(_ source: String) -> (kind: ListKind, tight: Bool, items: [ListItem]) {
        let blocks = parse(source).blocks
        guard blocks.count == 1, case .list(let kind, let tight, let items) = blocks[0] else {
            XCTFail("应是一个列表: \(blocks)")
            return (.unordered, true, [])
        }
        return (kind, tight, items)
    }

    // MARK: 标题与段落

    func testHeadingsAndParagraphs() {
        XCTAssertEqual(parse("# 一级\n\n正文一段。\n\n###### 六级").blocks, [
            .heading(level: 1, id: "一级", inlines: [.text("一级")]),
            .paragraph([.text("正文一段。")]),
            .heading(level: 6, id: "六级", inlines: [.text("六级")]),
        ])
    }

    func testAdjacentLinesFormOneParagraph() {
        XCTAssertEqual(parse("第一行\n第二行\n第三行").blocks, [.paragraph([.text("第一行第二行第三行")])])
        XCTAssertEqual(parse("one\ntwo\nthree").blocks, [.paragraph([.text("one two three")])])
    }

    func testSetextHeadings() {
        XCTAssertEqual(parse("标题 Setext\n=========\n\n副标题\n--------").blocks, [
            .heading(level: 1, id: "标题-setext", inlines: [.text("标题 Setext")]),
            .heading(level: 2, id: "副标题", inlines: [.text("副标题")]),
        ])
    }

    func testEmptyAndBlankDocuments() {
        XCTAssertTrue(parse("").blocks.isEmpty)
        XCTAssertTrue(parse("\n\n   \n\t\n").blocks.isEmpty)
    }

    // MARK: 代码

    func testFencedCodeKeepsLanguageAndContent() {
        XCTAssertEqual(parse("```swift title=例子\nlet x = 1\n\nlet y = 2\n```").blocks, [
            .code(language: "swift", code: "let x = 1\n\nlet y = 2"),
        ])
    }

    func testIndentedCodeHasNoLanguage() {
        XCTAssertEqual(parse("    缩进代码\n    第二行").blocks, [.code(language: nil, code: "缩进代码\n第二行")])
    }

    func testUnclosedFenceRunsToEnd() {
        XCTAssertEqual(parse("```\n没闭合\n").blocks, [.code(language: nil, code: "没闭合")])
    }

    // MARK: 引用与分割线

    func testQuoteHoldsBlocksAndNests() {
        let bullet = ListItem(checkbox: nil, blocks: [.paragraph([.text("列表")])])
        XCTAssertEqual(parse("> 引用段落\n>\n> - 列表\n>\n> > 嵌套引用\n\n---").blocks, [
            .quote([
                .paragraph([.text("引用段落")]),
                .list(.unordered, tight: true, items: [bullet]),
                .quote([.paragraph([.text("嵌套引用")])]),
            ]),
            .divider,
        ])
    }

    func testDividerVariants() {
        for divider in ["---", "***", "___", "- - -", "  *  *  *"] {
            XCTAssertEqual(parse("\(divider)\n\n正文").blocks.first, .divider, "分割线写法: \(divider.debugDescription)")
        }
    }

    // MARK: 列表

    func testNestedUnorderedList() {
        let (_, tight, items) = list("- 一级\n  - 二级\n    - 三级\n- 又一个一级")
        XCTAssertTrue(tight)
        XCTAssertEqual(items.map { $0.blocks[0].plainText }, ["一级", "又一个一级"])

        guard case .list(.unordered, true, let secondLevel) = items[0].blocks[1],
              case .list(.unordered, true, let thirdLevel) = secondLevel[0].blocks[1] else {
            return XCTFail("应有二级和三级子列表: \(items[0].blocks)")
        }
        XCTAssertEqual(secondLevel.map { $0.blocks[0].plainText }, ["二级"])
        XCTAssertEqual(thirdLevel.map { $0.blocks[0].plainText }, ["三级"])
    }

    func testOrderedListStartsAboveNineAndKeepsDelimiter() {
        let (tenth, tight, items) = list("10. 第十项\n11. 第十一项")
        XCTAssertEqual(tenth, .ordered(start: 10, delimiter: "."))
        XCTAssertTrue(tight)
        XCTAssertEqual(items.map { $0.blocks[0].plainText }, ["第十项", "第十一项"])

        XCTAssertEqual(list("5) 括号\n6) 括号").kind, .ordered(start: 5, delimiter: ")"))
    }

    func testTaskList() {
        let (_, _, items) = list("- [ ] 待办\n- [x] 完成\n- 普通项")
        XCTAssertEqual(items.map(\.checkbox), [false, true, nil])
        XCTAssertEqual(items.map { $0.blocks[0].plainText }, ["待办", "完成", "普通项"])
    }

    func testLooseWhenBlankLineSeparatesItems() {
        let (_, tight, items) = list("- 一\n- 二\n\n- 三")
        XCTAssertFalse(tight)
        XCTAssertEqual(items.count, 3)
    }

    func testLooseWhenItemHoldsTwoBlocksWithBlankLineBetween() {
        let (_, tight, items) = list("1. 第一段\n\n   第二段\n2. 另一项")
        XCTAssertFalse(tight)
        XCTAssertEqual(items[0].blocks.map(\.plainText), ["第一段", "第二段"])
        XCTAssertEqual(items.count, 2)
    }

    func testTightListWithContinuationLines() {
        let (_, tight, items) = list("- 一项\n  接着写\n- 二项")
        XCTAssertTrue(tight)
        XCTAssertEqual(items.map { $0.blocks[0].plainText }, ["一项接着写", "二项"])
    }

    func testItemStartingWithSublistOrCodeGetsLeadingParagraph() {
        let (_, _, items) = list("- - 子项\n- ```\n  代码\n  ```")
        XCTAssertEqual(items[0].blocks.first, .paragraph([]))
        guard case .list(.unordered, true, let sub) = items[0].blocks[1] else { return XCTFail("\(items[0].blocks)") }
        XCTAssertEqual(sub.map { $0.blocks[0].plainText }, ["子项"])
        XCTAssertEqual(items[1].blocks, [.paragraph([]), .code(language: nil, code: "代码")])
    }

    // MARK: 表格

    func testTableWithAlignmentAndInlineCells() {
        let row: [[InlineNode]] = [[.strong([.text("粗")])], [.code("码")], [.link(destination: "https://x.y", children: [.text("链")])]]
        XCTAssertEqual(parse("| 左 | 中 | 右 |\n|:---|:---:|---:|\n| **粗** | `码` | [链](https://x.y) |\n| 短 |").blocks, [
            .table(MarkdownTable(alignments: [.leading, .center, .trailing], head: [[.text("左")], [.text("中")], [.text("右")]], body: [row, [[.text("短")], [], []]])),
        ])
    }

    func testTableWithoutDelimiterRowIsAParagraph() {
        let document = parse("| 不是 | 表格 |\n| 第二行 | 没有 |")
        XCTAssertEqual(document.blocks.count, 1)
        guard case .paragraph = document.blocks[0] else { return XCTFail("应是段落: \(document.blocks)") }
    }

    // MARK: HTML

    func testHTMLBlockKeptAsSource() {
        let source = "<div align=\"center\">\n<img src=\"a.png\">\n</div>"
        XCTAssertEqual(parse(source).blocks, [.html(source)])
    }

    func testScriptStyleAndCommentOnlyBlocksAreHidden() {
        XCTAssertTrue(parse("<script>alert(1)</script>\n\n<style>a{}</style>\n\n<!-- 只有注释 -->\n").blocks.isEmpty)
    }

    // MARK: 源文件形态

    func testCRLFAndBOMAreNormalized() {
        let blocks = parse("\u{FEFF}# 标题\r\n\r\n| a | b |\r\n|---|---|\r\n| 1 | 2 |\r\n").blocks
        XCTAssertEqual(blocks[0], .heading(level: 1, id: "标题", inlines: [.text("标题")]))
        guard case .table(let table) = blocks[1] else { return XCTFail("CRLF 下表格也要认出来: \(blocks)") }
        XCTAssertEqual(table.head, [[.text("a")], [.text("b")]])
        XCTAssertEqual(table.body, [[[.text("1")], [.text("2")]]])
    }

    func testSmartPunctuationStaysAsTyped() {
        XCTAssertEqual(parse("\"引号\" -- 破折 ... 省略").blocks, [.paragraph([.text("\"引号\" -- 破折 ... 省略")])])
    }

    // MARK: 信息头

    func testFrontMatterIsNotRendered() {
        let document = parse("---\ntitle: 我的笔记\ntags: [a, b]\n---\n\n正文\n")
        XCTAssertEqual(document.metadata.title, "我的笔记")
        XCTAssertEqual(document.metadata.tags, ["a", "b"])
        XCTAssertEqual(document.metadata.frontMatter, "title: 我的笔记\ntags: [a, b]")
        XCTAssertEqual(document.blocks, [.paragraph([.text("正文")])])
        // 源码位置仍按原文件计：正文「正文」在第 6 行
        XCTAssertEqual(document.span(at: [0])?.lower.line, 6)
    }

    func testFrontMatterTitleForms() {
        XCTAssertEqual(parse("---\ntitle: \"带引号\"\n---\n").metadata.title, "带引号")
        XCTAssertEqual(parse("---\ntitle: 'It''s'\n---\n").metadata.title, "It's")
        XCTAssertEqual(parse("---\ntags:\n  - a\ndate: 2026-12-18 # 注释\n---\n").metadata, DocumentMetadata(title: nil, tags: ["a"], frontMatter: "tags:\n  - a\ndate: 2026-12-18 # 注释"))
        XCTAssertNil(parse("---\ntitle:\n---\n").metadata.title)
        XCTAssertNil(parse("---\ntitle: >\n  块标量\n---\n").metadata.title)
    }

    func testLeadingThematicBreakInProseIsNotFrontMatter() {
        let document = parse("---\n\n这是一段普通的话，不是信息头。\n\n---\n\n后面还有内容。\n")
        XCTAssertEqual(document.metadata, .empty)
        XCTAssertEqual(document.blocks, [
            .divider,
            .paragraph([.text("这是一段普通的话，不是信息头。")]),
            .divider,
            .paragraph([.text("后面还有内容。")]),
        ])
    }

    func testUnterminatedFrontMatterIsLeftAlone() {
        XCTAssertEqual(parse("---\ntitle: 没有闭合\n").metadata, .empty)
    }
}
