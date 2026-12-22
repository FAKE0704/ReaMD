import XCTest
@testable import MarkReaderCore

/// 脚注暂不支持：引用和定义都照原文显示，不丢内容，也不误伤代码
final class FootnoteEscaperTests: XCTestCase {
    // MARK: 改写本身

    func testDocumentWithoutDefinitionsIsUntouched() {
        let source = "脚注[^1]和 [链接](x)\n\n    缩进代码里的 [^0]: 也不算\n"
        let result = FootnoteEscaper.escape(source)
        XCTAssertEqual(result.text, source)
        XCTAssertEqual(result.originalColumn(9, onLine: 1), 9)
    }

    func testOnlyDefinitionLinesAreRewritten() {
        let result = FootnoteEscaper.escape("正文[^a]和[^ b ]都不动。\n\n[^a]: 第一条\n[^b]: 第二条\n")
        XCTAssertEqual(result.text, "正文[^a]和[^ b ]都不动。\n\n\\[^a]: 第一条  \n\\[^b]: 第二条  \n")
        // 第 14 列在插进去的反斜杠之后，要往前挪一格；反斜杠自己那一列和没改写的行照旧
        XCTAssertEqual(result.originalColumn(14, onLine: 3), 13)
        XCTAssertEqual(result.originalColumn(1, onLine: 3), 1)
        XCTAssertEqual(result.originalColumn(14, onLine: 1), 14)
    }

    func testLeavesFencedCodeAlone() {
        let source = "```markdown\n[^1]: 代码里的假定义\n```\n\n~~~\n[^1]: 也不是\n~~~\n\n[^1]: 真定义\n"
        let result = FootnoteEscaper.escape(source)
        XCTAssertEqual(result.text, "```markdown\n[^1]: 代码里的假定义\n```\n\n~~~\n[^1]: 也不是\n~~~\n\n\\[^1]: 真定义  \n")
    }

    func testIndentedDefinitionIsCode() {
        let source = "    [^x]: 缩进代码\n"
        XCTAssertEqual(FootnoteEscaper.escape(source).text, source)
    }

    // MARK: 落到解析结果上

    func testFootnotesShowUpAsLiteralTextAndNothingIsLost() {
        let document = MarkdownParser.parse("脚注这样写[^1]，还有[^note]。\n\n[^1]: 这里是脚注。\n[^note]: 带名字的\n    第二行\n")
        XCTAssertEqual(document.blocks, [
            .paragraph([.text("脚注这样写[^1]，还有[^note]。")]),
            .paragraph([.text("[^1]: 这里是脚注。"), .lineBreak, .text("[^note]: 带名字的"), .lineBreak, .text("第二行")]),
        ])
    }

    func testSourcePositionsCountFromTheOriginalFile() {
        // 「[^1]: 脚注」是 12 个字节，上界落在第 13 列；插进去的反斜杠不占位
        let document = MarkdownParser.parse("正文[^1] 结尾\n\n[^1]: 脚注\n\n后文")
        XCTAssertEqual(document.span(at: [0])?.upper, SourcePosition(line: 1, column: 18))
        XCTAssertEqual(document.span(at: [1]), SourceSpan(lower: .init(line: 3, column: 1), upper: .init(line: 3, column: 13)))
        XCTAssertEqual(document.span(at: [2])?.lower, SourcePosition(line: 5, column: 1))
    }

    func testFootnoteSyntaxInsideACodeBlockStaysVerbatim() {
        let document = MarkdownParser.parse("```re\n[^1]\n```\n\n[^1]: 说明\n")
        XCTAssertEqual(document.blocks, [
            .code(language: "re", code: "[^1]"),
            .paragraph([.text("[^1]: 说明")]),
        ])
    }
}
