import XCTest
@testable import MarkReaderCore

/// 手搭一棵块树，检查路径、大纲、文本单元和锚点这些与解析无关的行为
final class ParsedDocumentTests: XCTestCase {
    private let tree: [MarkdownBlock] = [
        .heading(level: 1, id: "开头", inlines: [.text("开头")]),
        .paragraph([.text("第一段")]),
        .list(.unordered, tight: true, items: [
            ListItem(checkbox: nil, blocks: [
                .paragraph([.text("项一")]),
                .quote([.paragraph([.text("项一里的引用")])]),
            ]),
            ListItem(checkbox: true, blocks: [.paragraph([.text("项二")])]),
        ]),
        .quote([
            .heading(level: 2, id: "引用里的标题", inlines: [.text("引用里的标题")]),
            .paragraph([.text("引用里的段落")]),
        ]),
        .divider,
        .paragraph([]),
        .code(language: "swift", code: "let x = 1"),
    ]
    private lazy var document = ParsedDocument(
        metadata: DocumentMetadata(title: "标题", frontMatter: "title: 标题"),
        blocks: tree,
        spans: ["2.0.1": SourceSpan(lower: .init(line: 10, column: 1), upper: .init(line: 11, column: 1))])

    func testWalkGivesDocumentOrderAndPaths() {
        var visited: [(MarkdownBlock, [Int])] = []
        document.walk { visited.append(($0, $1)) }

        XCTAssertEqual(visited.map { BlockPath.id($1) }, ["0", "1", "2", "2.0.0", "2.0.1", "2.0.1.0", "2.1.0", "3", "3.0", "3.1", "4", "5", "6"])
        XCTAssertEqual(visited[4].0, .quote([.paragraph([.text("项一里的引用")])]))
    }

    func testOutlineListsHeadingsInOrderIncludingNestedOnes() {
        XCTAssertEqual(document.outline.map(\.id), ["开头", "引用里的标题"])
        XCTAssertEqual(document.outline.map(\.level), [1, 2])
        XCTAssertEqual(document.outline[1].path, [3, 0])
    }

    func testTextUnitsAreLeavesOnly() {
        // 列表和引用是容器，不算单元；里面的内容各自算
        let texts = document.textUnits.map(\.text)
        XCTAssertEqual(texts, ["开头", "第一段", "项一", "项一里的引用", "项二", "引用里的标题", "引用里的段落", "let x = 1"])
        XCTAssertEqual(document.textUnits[3].id, "2.0.1.0")
    }

    func testSpanLookup() {
        XCTAssertEqual(document.span(at: [2, 0, 1])?.lastLine, 10)
        XCTAssertNil(document.span(at: [0]))
    }

    func testResolveAnchor() {
        XCTAssertEqual(document.resolveAnchor("#开头")?.level, 1)
        XCTAssertEqual(document.resolveAnchor("#%E5%BC%80%E5%A4%B4")?.id, "开头")
        XCTAssertNil(document.resolveAnchor("#不存在"))
        XCTAssertNil(document.resolveAnchor("#"))
        XCTAssertNil(document.resolveAnchor("https://example.com"))
    }

    func testPlainTextPerBlockKind() {
        XCTAssertEqual(tree[2].plainText, "项一\n项一里的引用\n项二")
        XCTAssertEqual(tree[3].plainText, "引用里的标题\n引用里的段落")
        XCTAssertEqual(tree[4].plainText, "")
        XCTAssertEqual(tree[6].plainText, "let x = 1")

        let table = MarkdownBlock.table(MarkdownTable(
            alignments: [.leading, .trailing],
            head: [[.text("列一"), .text("列二")]],
            body: [[[.strong([.text("a")]), .text("1")]]]))
        XCTAssertEqual(table.plainText, "列一列二\na1")
    }

    func testInlinePlainTextAndImages() {
        XCTAssertEqual(InlineNode.link(destination: "https://x.y", children: [.text("链"), .code("接")]).plainText, "链接")
        XCTAssertEqual(InlineNode.image(source: "a.png", alt: "图").plainText, "图")
        XCTAssertTrue([InlineNode.text("前"), .link(destination: "https://x.y", children: [.image(source: "a.png", alt: "图")])].containsImage)
        XCTAssertFalse([InlineNode.text("前"), .strong([.text("后")])].containsImage)
    }
}
