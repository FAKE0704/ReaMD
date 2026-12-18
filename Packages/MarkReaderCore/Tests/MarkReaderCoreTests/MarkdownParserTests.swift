import XCTest
@testable import MarkReaderCore

final class MarkdownParserTests: XCTestCase {

    func testHeadings() {
        let src = "# Title\n## Sub\n### Deep\nNot# a heading"
        let b = MarkdownParser.parse(src)
        XCTAssertEqual(b.count, 4)
        XCTAssertEqual(b[0], .heading(level: 1, text: "Title"))
        XCTAssertEqual(b[1], .heading(level: 2, text: "Sub"))
        XCTAssertEqual(b[2], .heading(level: 3, text: "Deep"))
        if case .paragraph(let t) = b[3] { XCTAssertEqual(t, "Not# a heading") } else { XCTFail("expected paragraph") }
    }

    func testParagraphMerging() {
        let b = MarkdownParser.parse("line one\nline two\n\nline three")
        XCTAssertEqual(b.count, 2)
        if case .paragraph(let t) = b[0] { XCTAssertEqual(t, "line one\nline two") } else { XCTFail() }
    }

    func testFencedCode() {
        let b = MarkdownParser.parse("```swift\nlet x = 1\nlet y = 2\n```\nafter")
        XCTAssertEqual(b.count, 2)
        XCTAssertEqual(b[0], .code(language: "swift", lines: ["let x = 1", "let y = 2"]))
        if case .paragraph(let t) = b[1] { XCTAssertEqual(t, "after") } else { XCTFail() }
    }

    func testUnclosedFence() {
        let b = MarkdownParser.parse("```\nno closing")
        XCTAssertEqual(b, [.code(language: nil, lines: ["no closing"])])
    }

    func testQuote() {
        XCTAssertEqual(MarkdownParser.parse("> a\n> b"), [.quote(lines: ["a", "b"])])
    }

    func testLists() {
        let b = MarkdownParser.parse("- one\n* two\n+ three\n1. four\n9. five")
        XCTAssertEqual(b.count, 5)
        XCTAssertEqual(b[0], .listItem(marker: "•", text: "one"))
        XCTAssertEqual(b[3], .listItem(marker: "1.", text: "four"))
        XCTAssertEqual(b[4], .listItem(marker: "9.", text: "five"))
    }

    func testDivider() {
        XCTAssertEqual(MarkdownParser.parse("a\n---\nb").count, 3)
        if case .divider = MarkdownParser.parse("a\n---\nb")[1] {} else { XCTFail("expected divider") }
        // 单独 --- 在文档开头也是分隔线
        if case .divider = MarkdownParser.parse("---")[0] {} else { XCTFail() }
    }

    func testDividerNotHeading() {
        // --- 紧跟前文按 CommonMark 是 setext 标题，但我们的轻量实现选择分隔线语义——锁定现状
        let b = MarkdownParser.parse("---\npara")
        XCTAssertEqual(b[0], .divider)
    }

    func testTable() {
        let src = "| A | B |\n|---|---|\n| 1 | 2 |\n| 3 | 4 |\nafter"
        let b = MarkdownParser.parse(src)
        XCTAssertEqual(b.count, 2)
        XCTAssertEqual(b[0], .table(header: ["A", "B"], rows: [["1", "2"], ["3", "4"]]))
        if case .paragraph(let t) = b[1] { XCTAssertEqual(t, "after") } else { XCTFail() }
    }

    func testTableNoTrailingPipe() {
        let b = MarkdownParser.parse("A | B\n--- | ---\n1 | 2")
        // 无首管道不触发表格分支（前导 | 是触发条件）——锁定现状为段落
        if case .paragraph = b[0] {} else { XCTFail("expected paragraph for pipeless table") }
    }

    func testTableNotTriggeredBySingleRow() {
        let b = MarkdownParser.parse("| A | B |\n| x | y |")
        // 第二行不是分隔行 → 不当表格
        if case .paragraph = b[0] {} else { XCTFail() }
    }

    func testStandaloneImage() {
        XCTAssertEqual(MarkdownParser.parse("![alt](https://x.com/a.png)"), [.image(url: "https://x.com/a.png")])
        // 行内混排的图片不算独立图块
        let b = MarkdownParser.parse("see ![a](x.png) now")
        if case .paragraph = b[0] {} else { XCTFail() }
    }

    func testEmptyAndBlank() {
        XCTAssertEqual(MarkdownParser.parse(""), [])
        XCTAssertEqual(MarkdownParser.parse("\n\n  \n"), [])
    }

    func testMixedDocument() {
        let src = """
        # Doc
        intro text

        > quote
        - item
        | H |
        |---|
        | v |
        ```
        code
        ```
        """
        let b = MarkdownParser.parse(src)
        guard case .heading(1, "Doc") = b[0],
              case .paragraph("intro text") = b[1],
              case .quote = b[2],
              case .listItem = b[3],
              case .table = b[4],
              case .code = b[5] else {
            XCTFail("unexpected: \(b)"); return
        }
        XCTAssertEqual(b.count, 6)
    }
}
