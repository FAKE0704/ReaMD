import XCTest
@testable import MarkReaderCore

/// 文档级的结构：标题锚点、大纲、文本单元、源码位置、解析速度
final class DocumentStructureTests: XCTestCase {
    // MARK: 标题锚点

    func testSlugFollowsGitHubRules() {
        let cases: [(heading: String, slug: String)] = [
            ("Hello World", "hello-world"),
            ("中文 标题", "中文-标题"),
            ("标题，带标点！", "标题带标点"),
            ("C++ 和 C#", "c-和-c"),
            ("--边缘--", "边缘"),
            ("!!!", "heading"),
        ]
        for entry in cases {
            XCTAssertEqual(HeadingSlugger.slug(entry.heading), entry.slug, entry.heading)
        }
    }

    func testDuplicateHeadingsGetNumberedSuffixesInDocumentOrder() {
        let document = MarkdownParser.parse("## 重复\n\n> ## 重复\n\n- #### 重复\n\n## 另一个")
        XCTAssertEqual(document.outline.map(\.id), ["重复", "重复-1", "重复-2", "另一个"])
        XCTAssertEqual(document.outline.map(\.path), [[0], [1, 0], [2, 0, 1], [3]])
    }

    func testOutlineTextIgnoresFormattingAndAnchorsResolve() {
        let document = MarkdownParser.parse("## 第二节 内容\n\n## **粗体**标题\n\n[跳过去](#第二节-内容) [编码的](#%E7%AC%AC%E4%BA%8C%E8%8A%82-%E5%86%85%E5%AE%B9)")
        XCTAssertEqual(document.outline.map(\.text), ["第二节 内容", "粗体标题"])
        XCTAssertEqual(document.outline.map(\.id), ["第二节-内容", "粗体标题"])
        XCTAssertEqual(document.resolveAnchor("#第二节-内容")?.path, [0])
        XCTAssertEqual(document.resolveAnchor("#%E7%AC%AC%E4%BA%8C%E8%8A%82-%E5%86%85%E5%AE%B9")?.id, "第二节-内容")
        XCTAssertNil(document.resolveAnchor("#不存在"))
        XCTAssertNil(document.resolveAnchor("#"))
        XCTAssertNil(document.resolveAnchor("https://example.com"))
    }

    // MARK: 文本单元

    func testTextUnitsCoverNestedLeavesWithStablePaths() {
        let document = MarkdownParser.parse("# 标题\n\n- 项一\n\n  > 引用段落\n\n- 项二\n\n---\n\n```js\nx\n```")
        XCTAssertEqual(document.textUnits.map(\.id), ["0", "1.0.0", "1.0.1.0", "1.1.0", "3"])
        XCTAssertEqual(document.textUnits.map(\.text), ["标题", "项一", "引用段落", "项二", "x"])
    }

    // MARK: 源码位置

    func testSpansAreRecordedForNestedBlocks() {
        let document = MarkdownParser.parse("# 标题\n\n> 引用里的\n> 段落\n\n- 项\n")
        XCTAssertEqual(document.span(at: [0])?.lastLine, 1)
        XCTAssertEqual(document.span(at: [1])?.lastLine, 4)
        XCTAssertEqual(document.span(at: [1, 0])?.lastLine, 4)
        XCTAssertEqual(document.span(at: [2, 0, 0])?.lower.line, 6)
    }

    func testSpanOfInsertedLeadingParagraphIsTheItemsSpan() {
        let document = MarkdownParser.parse("- ```\n  代码\n  ```")
        XCTAssertEqual(document.span(at: [0, 0, 0])?.lower.line, 1)
        XCTAssertEqual(document.span(at: [0, 0, 1])?.lower.line, 1)
    }

    func testSpansSkipDroppedBlocks() {
        let document = MarkdownParser.parse("<!-- 注释 -->\n\n正文")
        XCTAssertEqual(document.blocks.count, 1)
        XCTAssertEqual(document.span(at: [0])?.lower.line, 3)
        XCTAssertNil(document.span(at: [1]))
    }

    // MARK: 解析速度

    func testLargeDocumentParsesQuickly() {
        let paragraph = "这是一段用来测速的正文，里面有**粗体**、`代码`和[链接](https://example.com)。换一行再写一点内容。\n\n"
        let source = String(repeating: paragraph, count: 1500)
        let start = Date()
        let document = MarkdownParser.parse(source)
        let elapsed = Date().timeIntervalSince(start)
        print("解析 \(source.count) 个字符耗时 \(String(format: "%.3f", elapsed)) 秒")
        XCTAssertEqual(document.blocks.count, 1500)
        XCTAssertLessThan(elapsed, 2, "解析耗时 \(elapsed) 秒")
    }
}
