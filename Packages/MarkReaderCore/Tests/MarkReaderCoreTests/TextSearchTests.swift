import XCTest
@testable import MarkReaderCore

/// 文内搜索：数出来的命中和要画高亮的范围用的是同一份文字，顺序是阅读顺序
final class TextSearchTests: XCTestCase {
    private func parse(_ source: String) -> ParsedDocument { MarkdownParser.parse(source) }

    private func document(_ blocks: [MarkdownBlock]) -> ParsedDocument {
        ParsedDocument(metadata: .empty, blocks: blocks, spans: [:])
    }

    // MARK: - 整篇文档里的顺序和编号

    private let mixed = """
    # 标题有目标

    第一段有目标，还有一次目标。

    - 列表项一的目标
    - [x] 列表项二
      - 子项的目标

    > 引用里的目标

    > [!note] 提示标题有目标
    > 提示正文有目标

    | 表头目标 | 列二 |
    | --- | --- |
    | 目标 | 没目标 |

    ```swift
    let 目标 = 1 // 代码里的目标
    ```
    """

    func testHitsFollowReadingOrderAcrossEveryBlockKind() {
        let hits = parse(mixed).search("目标")
        XCTAssertEqual(hits.map(\.id), [
            "0#0",                  // 标题
            "1#0", "1#1",           // 段落里的两处
            "2.0.0#0",              // 列表项一
            "2.1.1.0.0#0",          // 列表项二下面的子列表：列表、项、块各一层
            "3.0#0",                // 引用
            "4.0#0",                // 提示框的正文
            "5#0", "5#1", "5#2",    // 表格：表头一格，正文行两格
            "6#0", "6#1",           // 代码块
        ])
        XCTAssertEqual(hits.map(\.path), [[0], [1], [1], [2, 0, 0], [2, 1, 1, 0, 0], [3, 0], [4, 0], [5], [5], [5], [6], [6]])
    }

    func testCalloutTitleAndCheckboxAreNotSearched() {
        let hits = parse(mixed).search("目标")
        // 提示框自己不算，只有里面的块算：标题里的“目标”没有命中，正文的一处算
        XCTAssertFalse(hits.contains { $0.path == [4] })
        XCTAssertEqual(hits.filter { $0.path.first == 4 }.map(\.id), ["4.0#0"])
        // 标题里的字、勾选框、提示框的标记都找不到
        XCTAssertTrue(parse(mixed).search("提示标题").isEmpty)
        XCTAssertTrue(parse(mixed).search("[x]").isEmpty)
        XCTAssertTrue(parse(mixed).search("[!note]").isEmpty)
    }

    func testDividerAndEmptyParagraphsContributeNothing() {
        // 分割线、空段落、只有空白的段落都不产生命中
        XCTAssertEqual(parse("命中\n\n---\n\n&nbsp;\n").search("命中").map(\.id), ["0#0"])
        let empty = document([.paragraph([.text("命中")]), .divider, .paragraph([])])
        XCTAssertEqual(empty.search("命中").map(\.id), ["0#0"])
    }

    func testIndexRestartsAtZeroInEveryBlockAndCountsAcrossPieces() {
        XCTAssertEqual(parse("命中命中\n\n命中命中命中\n").search("命中").map(\.id), ["0#0", "0#1", "1#0", "1#1", "1#2"])

        // 一段文字里夹着图片：图片前后的文字各找各的，编号接着数
        let split = document([.paragraph([.text("命中命中"), .image(source: "a.png", alt: "图"), .text("命中")])])
        XCTAssertEqual(split.search("命中").map(\.id), ["0#0", "0#1", "0#2"])
    }

    func testTableCellsAreSearchedOneByOneLeftToRight() {
        let table = "| 甲乙甲乙 | 乙甲 |\n| --- | --- |\n| 甲乙甲乙甲乙 | 丙 |\n"
        // 表头第一格两处，第二格没有；正文行第一格三处，第二格没有
        XCTAssertEqual(parse(table).search("甲乙").map(\.id), ["0#0", "0#1", "0#2", "0#3", "0#4"])
        // 跨单元格的接不上：表头两格之间、正文行两格之间都一样
        XCTAssertTrue(parse("| 甲 | 乙 |\n| --- | --- |\n| 乙 | 甲 |\n").search("甲乙").isEmpty)
        XCTAssertTrue(parse("| 甲 | 乙 |\n| --- | --- |\n| 乙 | 甲 |\n").search("乙甲").isEmpty)
    }

    // MARK: - 匹配的规则

    func testCaseInsensitiveForLatin() {
        let parsed = parse("Swift SWIFT swift\n\nÉcole école\n")
        XCTAssertEqual(parsed.search("swift").map(\.id), ["0#0", "0#1", "0#2"])
        XCTAssertEqual(parsed.search("SWIFT").count, 3)
        XCTAssertEqual(parsed.search("école").map(\.id), ["1#0", "1#1"])
    }

    func testCJKMatchesAreCountedByCharacter() {
        let parsed = parse("中文测试中文，中文\n")
        XCTAssertEqual(parsed.search("中文").count, 3)
        XCTAssertEqual(parsed.search("测试").count, 1)
        XCTAssertEqual(parsed.search("文测").count, 1)
    }

    func testMatchesDoNotOverlap() {
        XCTAssertEqual(TextSearch.ranges(of: "aa", in: "aaa").count, 1)
        XCTAssertEqual(TextSearch.ranges(of: "aa", in: "aaaa").count, 2)
        XCTAssertEqual(TextSearch.ranges(of: "aba", in: "ababa").count, 1)
    }

    func testOnlyCaseIsFolded() {
        // 变音符号、全角半角不同就算不同
        XCTAssertTrue(parse("cafe\n").search("café").isEmpty)
        XCTAssertTrue(parse("ＡＢ\n").search("ab").isEmpty)
    }

    func testNoMatchAcrossImageOrEmbed() {
        let parsed = document([
            .paragraph([.text("ab"), .image(source: "a.png", alt: ""), .text("cd")]),
            .paragraph([.text("ab"), .embed(target: "图.png", argument: nil), .text("cd")]),
        ])
        XCTAssertEqual(parsed.search("ab").map(\.id), ["0#0", "1#0"])
        // 编号数的是命中，不是片段：第一段文字里没有，第二段里的就是第 0 处
        XCTAssertEqual(parsed.search("cd").map(\.id), ["0#0", "1#0"])
        // 整段的纯文字是 "abcd"，但图片两边各是各的，"bc" 不算
        XCTAssertTrue(parsed.search("bc").isEmpty)
    }

    func testMatchInsideFormattedTextAndWikilink() {
        let parsed = document([
            .paragraph([.link(destination: "https://x.y", children: [.text("显"), .emphasis([.text("示")]), .text("文字")])]),
            .paragraph([.wikilink(target: "笔记#标题", children: [])]),
            .paragraph([.wikilink(target: "笔记#标题", children: [.text("别名")])]),
        ])
        // 强调、链接不切开文字，跨节点的也能找到
        XCTAssertEqual(parsed.search("显示").map(\.id), ["0#0"])
        // 没写显示文字的双链按目标找；写了的只找显示文字
        XCTAssertEqual(parsed.search("标题").map(\.id), ["1#0"])
        XCTAssertEqual(parsed.search("笔记").map(\.id), ["1#0"])
        XCTAssertEqual(parsed.search("别名").map(\.id), ["2#0"])
    }

    func testShortOrEmptyQueryHasNoHits() {
        XCTAssertTrue(parse("aaaa aa\n").search("a").isEmpty)
        XCTAssertTrue(parse("aaaa aa\n").search("").isEmpty)
        XCTAssertTrue(TextSearch.ranges(of: "a", in: "aaa").isEmpty)
        XCTAssertTrue(TextSearch.ranges(of: "", in: "aaa").isEmpty)
        XCTAssertTrue(TextSearch.ranges(of: "aa", in: "").isEmpty)
    }

    func testSearchHitIDAndEquality() {
        let hit = SearchHit(path: [2, 0, 1], index: 3)
        XCTAssertEqual(hit.id, "2.0.1#3")
        XCTAssertEqual(hit, SearchHit(path: [2, 0, 1], index: 3))
        XCTAssertNotEqual(hit, SearchHit(path: [2, 0, 1], index: 2))
    }

    // MARK: - TextSearch.ranges

    func testRangesSliceToTheQuery() {
        let text = "Hello world, HELLO"
        let ranges = TextSearch.ranges(of: "hello", in: text)
        XCTAssertEqual(ranges.map { text[$0] }, ["Hello", "HELLO"])
        XCTAssertEqual(text[ranges[1]].lowercased(), "hello")
    }

    func testRangesWithEmojiAndCombiningSequence() {
        let emoji = "👍ab👍👍ab"
        let emojiRanges = TextSearch.ranges(of: "ab", in: emoji)
        XCTAssertEqual(emojiRanges.map { emoji[$0] }, ["ab", "ab"])
        XCTAssertEqual(emoji[..<emojiRanges[1].lowerBound], "👍ab👍👍")

        let combined = "e\u{301}ab e\u{301}ab"
        let combinedRanges = TextSearch.ranges(of: "ab", in: combined)
        XCTAssertEqual(combinedRanges.map { combined[$0] }, ["ab", "ab"])
        // 范围的边界落在字符上：e 加组合重音是一个字符，第二处从它后面开始
        XCTAssertEqual(combined[..<combinedRanges[1].lowerBound], "e\u{301}ab e\u{301}")
    }

    func testRangesAreInOrderAndDisjoint() {
        let ranges = TextSearch.ranges(of: "ab", in: "ababab")
        XCTAssertEqual(ranges.map { "ababab"[$0] }, ["ab", "ab", "ab"])
        for (previous, next) in zip(ranges, ranges.dropFirst()) {
            XCTAssertLessThanOrEqual(previous.upperBound, next.lowerBound)
        }
        XCTAssertTrue(TextSearch.ranges(of: "zz", in: "ababab").isEmpty)
    }

    // MARK: - inlineRuns

    private let image = InlineNode.image(source: "a.png", alt: "图")
    private let embed = InlineNode.embed(target: "图.png", argument: "300")

    func testInlineRunsTextOnly() {
        XCTAssertEqual([InlineNode]().inlineRuns, [])
        XCTAssertEqual([InlineNode.text("只有文字"), .lineBreak, .code("x")].inlineRuns, [.text([.text("只有文字"), .lineBreak, .code("x")])])
    }

    func testInlineRunsWithImageAtTheEdges() {
        // 开头、中间、结尾的文字是分开的片段
        XCTAssertEqual([.text("前"), image].inlineRuns, [.text([.text("前")]), .image(source: "a.png", alt: "图")])
        XCTAssertEqual([image, .text("后")].inlineRuns, [.image(source: "a.png", alt: "图"), .text([.text("后")])])
        XCTAssertEqual([.text("前"), image, .text("后")].inlineRuns, [
            .text([.text("前")]), .image(source: "a.png", alt: "图"), .text([.text("后")]),
        ])
        XCTAssertEqual([.text("前"), .text("后")].inlineRuns, [.text([.text("前"), .text("后")])])
    }

    func testInlineRunsWithoutEmptyPieces() {
        // 只有图片，或图片连着嵌入：不补空的文字片段
        XCTAssertEqual([image].inlineRuns, [.image(source: "a.png", alt: "图")])
        XCTAssertEqual([image, embed, image].inlineRuns, [
            .image(source: "a.png", alt: "图"),
            .embed(target: "图.png", argument: "300"),
            .image(source: "a.png", alt: "图"),
        ])
        XCTAssertEqual([embed, .text("后")].inlineRuns, [.embed(target: "图.png", argument: "300"), .text([.text("后")])])
    }

    func testNestedImageDoesNotSplit() {
        // 套在强调、链接、双链里的图片留在文字片段里，节点原样不动
        let nodes: [InlineNode] = [
            .text("前"),
            .emphasis([.text("中"), image]),
            .link(destination: "https://x.y", children: [embed]),
            .wikilink(target: "笔记", children: [image]),
            .text("后"),
        ]
        XCTAssertEqual(nodes.inlineRuns, [.text(nodes)])
    }
}
