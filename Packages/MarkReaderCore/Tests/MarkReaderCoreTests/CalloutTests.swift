import XCTest
@testable import MarkReaderCore

/// Obsidian 的提示框：引用的第一行是 `[!类型]`
final class CalloutTests: XCTestCase {
    private func parse(_ source: String) -> ParsedDocument { MarkdownParser.parse(source) }

    private func callout(_ type: String, _ title: String?, folding: MarkdownCallout.Folding = .fixed, _ children: [MarkdownBlock]) -> MarkdownBlock {
        .callout(MarkdownCallout(type: type, title: title, folding: folding, children: children))
    }

    // MARK: 基本写法

    func testTitleAndBody() {
        // 标题那一行的后续内容是第一块
        XCTAssertEqual(parse("> [!note] 标题\n> 正文\n> 第二行\n").blocks, [
            callout("note", "标题", [.paragraph([.text("正文第二行")])]),
        ])
        XCTAssertEqual(parse("> [!note] 标题\n>\n> 正文\n").blocks, [
            callout("note", "标题", [.paragraph([.text("正文")])]),
        ])
        // 偷懒的续行也算第一段
        XCTAssertEqual(parse("> [!note] 标题\nlazy line\nmore\n").blocks, [
            callout("note", "标题", [.paragraph([.text("lazy line more")])]),
        ])
    }

    func testMarkerAloneLeavesTheOtherBlocks() {
        XCTAssertEqual(parse("> [!note]\n> 正文\n").blocks, [callout("note", nil, [.paragraph([.text("正文")])])])
        let bullet = ListItem(checkbox: nil, blocks: [.paragraph([.text("项")])])
        XCTAssertEqual(parse("> [!note]\n>\n> - 项\n>\n> ```\n> 代码\n> ```\n>\n> | 列 |\n> | - |\n> | 格 |\n").blocks, [callout("note", nil, [
            .list(.unordered, tight: true, items: [bullet]),
            .code(language: nil, code: "代码"),
            .table(MarkdownTable(alignments: [.leading], head: [[.text("列")]], body: [[[.text("格")]]])),
        ])])
        // 只有标记一行
        XCTAssertEqual(parse("> [!note]\n").blocks, [callout("note", nil, [])])
        XCTAssertEqual(parse("> [!note] 只有标题\n").blocks, [callout("note", "只有标题", [])])
    }

    func testNoTitleAndFolding() {
        XCTAssertEqual(parse("> [!note]\n> 正文\n").blocks, [callout("note", nil, [.paragraph([.text("正文")])])])
        XCTAssertEqual(parse("> [!note]- 折叠\n> 正文\n").blocks, [callout("note", "折叠", folding: .collapsed, [.paragraph([.text("正文")])])])
        // 带 `+`：展开着，但可以收起；什么都不带就固定展开
        XCTAssertEqual(parse("> [!note]+\n> 正文\n").blocks, [callout("note", nil, folding: .expanded, [.paragraph([.text("正文")])])])
        XCTAssertEqual(parse("> [!note]-\n> 正文\n").blocks, [callout("note", nil, folding: .collapsed, [.paragraph([.text("正文")])])])
    }

    func testTypeIsLowerCasedAndUnknownTypesAreKept() {
        XCTAssertEqual(parse("> [!NOTE]\n").blocks, [callout("note", nil, [])])
        XCTAssertEqual(parse("> [!My-Type_9]+\n> 正文\n").blocks, [callout("my-type_9", nil, folding: .expanded, [.paragraph([.text("正文")])])])
    }

    func testTitleKeepsTextNotFormatting() {
        XCTAssertEqual(parse("> [!note] 标题 *斜* **粗** `码`\n> 正文\n").blocks, [
            callout("note", "标题 斜 粗 码", [.paragraph([.text("正文")])]),
        ])
        // 标题里的双链只算显示文字
        XCTAssertEqual(parse("> [!note] 参见 [[笔记|别名]]\n").blocks, [callout("note", "参见 别名", [])])
        // 标题行尾的两个空格是硬换行，不是标题的一部分
        XCTAssertEqual(parse("> [!note] 标题  \n> 正文\n").blocks, [callout("note", "标题", [.paragraph([.text("正文")])])])
    }

    func testNestedCallout() {
        let inner = MarkdownCallout(type: "tip", title: "内层", folding: .collapsed, children: [
            .paragraph([.text("内容")]), .quote([.paragraph([.text("更深的引用")])]),
        ])
        XCTAssertEqual(parse("> [!note] 外层\n> > [!tip]- 内层\n> > 内容\n> > > 更深的引用\n> - 项\n").blocks, [
            callout("note", "外层", [
                .callout(inner),
                .list(.unordered, tight: true, items: [ListItem(checkbox: nil, blocks: [.paragraph([.text("项")])])]),
            ]),
        ])
        // 只有提示框的引用，第一行后面空一行，余下的块分开算
        XCTAssertEqual(parse("> > [!tip] 内层\n> > 内容\n> >\n> > 另一段\n").blocks, [
            .quote([.callout(MarkdownCallout(type: "tip", title: "内层", folding: .fixed, children: [
                .paragraph([.text("内容")]), .paragraph([.text("另一段")]),
            ]))]),
        ])
    }

    // MARK: 不是提示框的情况

    func testMarkerNotAtTheVeryStartLeavesAQuote() {
        // 不在第一行
        XCTAssertEqual(parse("> 正文\n> [!note]\n").blocks, [.quote([.paragraph([.text("正文 [!note]")])])])
        // 第一行标记前有别的文字
        XCTAssertEqual(parse("> 前言 [!note] 标题\n").blocks, [.quote([.paragraph([.text("前言 [!note] 标题")])])])
        // 第一块不是段落
        XCTAssertEqual(parse("> - [!note]\n>   项\n").blocks, [
            .quote([.list(.unordered, tight: true, items: [ListItem(checkbox: nil, blocks: [.paragraph([.text("[!note] 项")])])])]),
        ])
        // 转义了
        XCTAssertEqual(parse("> \\[!note] 标题\n> 正文\n").blocks, [.quote([.paragraph([.text("[!note] 标题正文")])])])
        // 类型里有空格、类型是空的、类型里有中文
        XCTAssertEqual(parse("> [!note ] 标题\n").blocks, [.quote([.paragraph([.text("[!note ] 标题")])])])
        XCTAssertEqual(parse("> [!] 标题\n").blocks, [.quote([.paragraph([.text("[!] 标题")])])])
        XCTAssertEqual(parse("> [!提示] 标题\n").blocks, [.quote([.paragraph([.text("[!提示] 标题")])])])
        // 行内 HTML 开头，文字不是从段落开头起的
        XCTAssertEqual(parse("> <b>[!note] 标题</b>\n").blocks, [.quote([.paragraph([.text("[!note] 标题")])])])
    }

    // MARK: 文档结构

    func testCalloutIsAContainerForPathsOutlineAndTextUnits() {
        let document = parse("> [!note] 标题\n> 开头\n>\n> ## 小节\n>\n> 结尾 [[笔记]]\n\n后面\n")
        XCTAssertEqual(document.blocks, [callout("note", "标题", [
            .paragraph([.text("开头")]),
            .heading(level: 2, id: "小节", inlines: [.text("小节")]),
            .paragraph([.text("结尾 "), .wikilink(target: "笔记", children: [])]),
        ]), .paragraph([.text("后面")])])
        XCTAssertEqual(document.outline.map(\.path), [[0, 1]])
        XCTAssertEqual(document.outline.map(\.id), ["小节"])
        XCTAssertEqual(document.resolveAnchor("#小节")?.path, [0, 1])
        XCTAssertEqual(document.textUnits.map(\.id), ["0.0", "0.1", "0.2", "1"])
        XCTAssertEqual(document.textUnits.map(\.text), ["开头", "小节", "结尾 笔记", "后面"])
        // 标记那一行的余下部分沿用整个第一段的源码位置；其余的块各记各的
        XCTAssertEqual(document.span(at: [0])?.lastLine, 6)
        XCTAssertEqual(document.span(at: [0, 0])?.lower.line, 1)
        XCTAssertEqual(document.span(at: [0, 0])?.lastLine, 2)
        XCTAssertEqual(document.span(at: [0, 1])?.lower.line, 4)
        XCTAssertEqual(document.span(at: [0, 2])?.lower.line, 6)
        XCTAssertEqual(document.span(at: [1])?.lower.line, 8)
    }

    func testHeadingsInCalloutsShareTheSlugSequence() {
        let document = MarkdownParser.parse("## 重复\n\n> [!note]\n> ## 重复\n\n- > [!tip]\n  > ## 重复")
        XCTAssertEqual(document.outline.map(\.id), ["重复", "重复-1", "重复-2"])
        // 列表项以引用开头时前面补了一个空段落，所以多一层
        XCTAssertEqual(document.outline.map(\.path), [[0], [1, 0], [2, 0, 1, 0]])
    }

    func testPlainText() {
        XCTAssertEqual(parse("> [!note] 标题\n> 正文\n").blocks[0].plainText, "标题正文")
        XCTAssertEqual(parse("> [!note]\n> 正文\n").blocks[0].plainText, "正文")
        XCTAssertEqual(parse("> [!note] 标题\n").blocks[0].plainText, "标题")
    }
}
