import XCTest
@testable import MarkReaderCore

/// 行内格式、换行规则、图片
final class InlineTests: XCTestCase {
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

    // MARK: 格式

    func testEmphasisStrongStrikethroughAndCode() {
        XCTAssertEqual(inlines("**粗** *斜* ~~删~~ `码` ***又粗又斜***"), [
            .strong([.text("粗")]), .text(" "),
            .emphasis([.text("斜")]), .text(" "),
            .strikethrough([.text("删")]), .text(" "),
            .code("码"), .text(" "),
            .emphasis([.strong([.text("又粗又斜")])]),
        ])
    }

    func testFormattingSpansLineBreaks() {
        XCTAssertEqual(inlines("**粗体\n接着**"), [.strong([.text("粗体接着")])])
    }

    func testEscapesAndEntities() {
        XCTAssertEqual(inlines("\\*不是斜体\\* &amp; &copy; &#20013;"), [.text("*不是斜体* & © 中")])
    }

    // MARK: 链接

    func testLinks() {
        XCTAssertEqual(inlines("[文字](https://x.y \"标题\") 和 <https://auto.link>"), [
            .link(destination: "https://x.y", children: [.text("文字")]), .text(" 和 "),
            .link(destination: "https://auto.link", children: [.text("https://auto.link")]),
        ])
    }

    /// Obsidian 的另一种链接写法：关掉「使用 [[Wikilinks]]」后它写 `[文字](笔记.md)`。地址照写的原样给出，
    /// 百分号编码不解、`.md` 不去，是不是库里的笔记到库里去找的时候再说（`VaultIndex.markdownLink`）
    func testMarkdownLinksToNotesKeepTheAddressAsWritten() {
        XCTAssertEqual(inlines("[卡片盒笔记法](项目/读书/卡片盒笔记法.md)"), [
            .link(destination: "项目/读书/卡片盒笔记法.md", children: [.text("卡片盒笔记法")]),
        ])
        XCTAssertEqual(inlines("[带标题](日记/2026-12-17.md#遗留)"), [
            .link(destination: "日记/2026-12-17.md#遗留", children: [.text("带标题")]),
        ])
        XCTAssertEqual(inlines("[编码过的](%E5%8D%A1%E7%89%87%E7%89%87.md)"), [
            .link(destination: "%E5%8D%A1%E7%89%87%E7%89%87.md", children: [.text("编码过的")]),
        ])
        // 文件名里有空格：Obsidian 写成 %20，也可能用尖括号括起来
        XCTAssertEqual(inlines("[带空格](<参考/带 空格 的笔记.md>)"), [
            .link(destination: "参考/带 空格 的笔记.md", children: [.text("带空格")]),
        ])
        // 指向本篇里的标题
        XCTAssertEqual(inlines("[页内](#常用入口)"), [.link(destination: "#常用入口", children: [.text("页内")])])
    }

    func testLinkReferenceDefinitionsAreResolvedAndLeaveNoTrace() {
        XCTAssertEqual(parse("参见[参考]和[另一个][]。\n\n[参考]: https://example.com \"标题\"\n[另一个]: <https://other.example.com>").blocks, [
            .paragraph([
                .text("参见"),
                .link(destination: "https://example.com", children: [.text("参考")]),
                .text("和"),
                .link(destination: "https://other.example.com", children: [.text("另一个")]),
                .text("。"),
            ]),
        ])
    }

    func testSyntaxOutsideTheSpecStaysLiteral() {
        XCTAssertEqual(inlines("脚注[^1]。"), [.text("脚注[^1]。")])
    }

    // MARK: 换行

    func testHardBreaks() {
        // 硬换行照原样断开；中间那个软换行两侧都是中文，不留空格
        XCTAssertEqual(inlines("行尾两格  \n下一行\n反斜杠\\\n再一行"), [
            .text("行尾两格"), .lineBreak, .text("下一行反斜杠"), .lineBreak, .text("再一行"),
        ])
    }

    func testSoftBreakBetweenChineseLeavesNoSpace() {
        XCTAssertEqual(inlines("中文换行\n不留空格"), [.text("中文换行不留空格")])
        XCTAssertEqual(inlines("他说：\n“你好”"), [.text("他说：“你好”")])
        XCTAssertEqual(inlines("等等……\n还有"), [.text("等等……还有")])
    }

    func testSoftBreakElsewhereLeavesOneSpace() {
        XCTAssertEqual(inlines("one two\nthree four"), [.text("one two three four")])
        XCTAssertEqual(inlines("中文\nEnglish"), [.text("中文 English")])
        XCTAssertEqual(inlines("English\n中文"), [.text("English 中文")])
    }

    func testSoftBreakLooksAcrossInlineBoundaries() {
        XCTAssertEqual(inlines("**粗体**\n接着"), [.strong([.text("粗体")]), .text("接着")])
        XCTAssertEqual(inlines("one **two**\nthree"), [.text("one "), .strong([.text("two")]), .text(" three")])
    }

    func testSoftBreakNextToAnImageKeepsTheSpace() {
        XCTAssertEqual(inlines("前 ![图](a.png)\n后"), [.text("前 "), .image(source: "a.png", alt: "图"), .text(" 后")])
    }

    // MARK: 行内 HTML

    func testInlineHTMLIsStrippedAndBrBreaks() {
        XCTAssertEqual(inlines("和 <b>加粗</b> 行内<br>换行<!-- 注释 -->"), [.text("和 加粗 行内"), .lineBreak, .text("换行")])
    }

    func testBrTagVariants() {
        XCTAssertEqual(inlines("上<br/>下<BR />末"), [.text("上"), .lineBreak, .text("下"), .lineBreak, .text("末")])
    }

    // MARK: 图片

    func testImagesInlineStandaloneAndInsideLink() {
        XCTAssertEqual(inlines("段落中 ![图](a.png) 的图片"), [.text("段落中 "), .image(source: "a.png", alt: "图"), .text(" 的图片")])
        XCTAssertEqual(inlines("![独立图片](b.jpg \"标题\")"), [.image(source: "b.jpg", alt: "独立图片")])
        XCTAssertEqual(inlines("[![带链接的图](c.png)](https://x.y)"), [.link(destination: "https://x.y", children: [.image(source: "c.png", alt: "带链接的图")])])
    }

    func testImageAltIsPlainText() {
        XCTAssertEqual(inlines("![*斜*体 **粗** `码`](d.png)"), [.image(source: "d.png", alt: "斜体 粗 码")])
    }

    func testParagraphWithOnlyAnImageIsStillAParagraph() {
        XCTAssertEqual(parse("![](a.png)").blocks, [.paragraph([.image(source: "a.png", alt: "")])])
    }
}
