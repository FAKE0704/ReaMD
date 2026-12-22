import XCTest
@testable import MarkReaderCore

/// 读到的位置按内容认块：锚点文字怎么来、重复开头靠序号、改过几个字还认得回来
final class ReadingAnchorTests: XCTestCase {
    private func parse(_ source: String) -> ParsedDocument { MarkdownParser.parse(source) }

    private func document(_ blocks: [MarkdownBlock]) -> ParsedDocument {
        ParsedDocument(metadata: .empty, blocks: blocks, spans: [:])
    }

    private func anchor(_ text: String, _ ordinal: Int = 0) -> ReadingPosition.Anchor {
        .init(text: text, ordinal: ordinal)
    }

    // MARK: - 锚点文字

    func testAnchorTextCollapsesWhitespaceAndTrims() throws {
        let table = AnchorTable(document([.paragraph([.text("  开头\t\t中间"), .lineBreak, .text("  结尾  ")])]))
        XCTAssertEqual(try XCTUnwrap(table.anchor(for: [0])), anchor("开头 中间 结尾"))

        // 只有空白就是空的
        let blank = AnchorTable(document([.paragraph([.text(" \t\n ")])]))
        XCTAssertEqual(try XCTUnwrap(blank.anchor(for: [0])), anchor(""))
    }

    func testAnchorTextKeepsFullWidthCharactersAndCutsAtTwentyCharacters() throws {
        let long = "全角文字也有二十个字符的话就截断，后面的不要了"
        let cut = try XCTUnwrap(AnchorTable(document([.paragraph([.text(long)])])).anchor(for: [0]))
        XCTAssertEqual(cut.text, String(long.prefix(20)))
        XCTAssertEqual(cut.text.count, 20)
        XCTAssertNotEqual(cut.text, long)

        // 按字符数算，不按 UTF-16 或字节：表情也留 20 个
        let emojis = Array(repeating: "👍", count: 25).joined()
        let emojiAnchor = try XCTUnwrap(AnchorTable(document([.paragraph([.text(emojis)])])).anchor(for: [0]))
        XCTAssertEqual(emojiAnchor.text.count, 20)

        // 全角空格、不断行空格也是空白
        let spaces = AnchorTable(document([.paragraph([.text("甲\u{3000}\u{3000}乙\u{00A0}丙")])]))
        XCTAssertEqual(try XCTUnwrap(spaces.anchor(for: [0])), anchor("甲 乙 丙"))
    }

    func testEmptyBlocksGetEmptyAnchorsToldApartByOrdinal() throws {
        let table = AnchorTable(document([
            .list(.unordered, tight: true, items: [ListItem(checkbox: nil, blocks: [.paragraph([])])]),
            .divider,
            .paragraph([]),
        ]))
        XCTAssertEqual(table.anchor(for: [0]), anchor(""))           // 列表：里面的段落是空的
        XCTAssertEqual(table.anchor(for: [0, 0, 0]), anchor("", 1))
        XCTAssertEqual(table.anchor(for: [1]), anchor("", 2))        // 分割线
        XCTAssertEqual(table.anchor(for: [2]), anchor("", 3))

        // 空的也只按完全一样认：序号不对就没有
        XCTAssertEqual(table.path(for: anchor("", 2)), [1])
        XCTAssertNil(table.path(for: anchor("", 4)))
    }

    func testOrdinalsCountBlocksWithTheSameBeginning() throws {
        let table = AnchorTable(parse("相同\n\n别的\n\n相同\n\n相同\n"))
        XCTAssertEqual(try XCTUnwrap(table.anchor(for: [0])), anchor("相同", 0))
        XCTAssertEqual(try XCTUnwrap(table.anchor(for: [1])), anchor("别的", 0))
        XCTAssertEqual(try XCTUnwrap(table.anchor(for: [2])), anchor("相同", 1))
        XCTAssertEqual(try XCTUnwrap(table.anchor(for: [3])), anchor("相同", 2))
        XCTAssertEqual(table.path(for: anchor("相同", 2)), [3])
    }

    // MARK: - 容器和里面的块

    private let mixed = """
    # 标题

    - 项一
      - 项一的子项
    - 项二

    > 引用里的段落

    > [!note] 提示
    > 提示里的段落

    ```text
    代码块
    ```
    """

    func testContainersAndTheirChildrenEachGetAnAnchor() throws {
        let table = AnchorTable(parse(mixed))
        XCTAssertEqual(try XCTUnwrap(table.anchor(for: [0])), anchor("标题"))
        // 列表自己算一个：里面各项的文字连起来
        XCTAssertEqual(try XCTUnwrap(table.anchor(for: [1])), anchor("项一 项一的子项 项二"))
        XCTAssertEqual(try XCTUnwrap(table.anchor(for: [1, 0, 0])), anchor("项一"))
        // 子列表和它项里的段落文字一样，按序号分
        XCTAssertEqual(try XCTUnwrap(table.anchor(for: [1, 0, 1])), anchor("项一的子项", 0))
        XCTAssertEqual(try XCTUnwrap(table.anchor(for: [1, 0, 1, 0, 0])), anchor("项一的子项", 1))
        XCTAssertEqual(try XCTUnwrap(table.anchor(for: [1, 1, 0])), anchor("项二"))
        XCTAssertEqual(try XCTUnwrap(table.anchor(for: [2])), anchor("引用里的段落"))
        XCTAssertEqual(try XCTUnwrap(table.anchor(for: [2, 0])), anchor("引用里的段落", 1))
        // 提示框的文字是 `plainText`：标题和正文连在一起，中间没有分隔
        XCTAssertEqual(try XCTUnwrap(table.anchor(for: [3])), anchor("提示提示里的段落"))
        XCTAssertEqual(try XCTUnwrap(table.anchor(for: [3, 0])), anchor("提示里的段落"))
        XCTAssertEqual(try XCTUnwrap(table.anchor(for: [4])), anchor("代码块"))
    }

    func testRoundTripHoldsForEveryBlockOfAMixedDocument() throws {
        let parsed = parse(mixed)
        let table = AnchorTable(parsed)
        var paths: [[Int]] = []
        parsed.walk { _, path in paths.append(path) }
        // 列表项自己不算，列表和项里的块各算：11 个
        XCTAssertEqual(paths.count, 11)
        for path in paths {
            XCTAssertEqual(table.path(for: try XCTUnwrap(table.anchor(for: path))), path)
        }
    }

    // MARK: - 改过之后还认得回来

    func testEditedBlockIsFoundThroughTheRelaxedPass() throws {
        let before = parse("一二三四五六七八九十十一十二十三十四十五\n\n别的段落\n")
        let saved = try XCTUnwrap(AnchorTable(before).anchor(for: [0]))
        XCTAssertEqual(saved.text, "一二三四五六七八九十十一十二十三十四十五")

        // 后半段改了：前一半还对得上，序号也一样
        XCTAssertEqual(AnchorTable(parse("一二三四五六七八九十全改了\n\n别的段落\n")).path(for: saved), [0])
        // 文字变长了也算
        XCTAssertEqual(AnchorTable(parse("一二三四五六七八九十十一十二十三十四十五十六七\n\n别的段落\n")).path(for: saved), [0])
        // 前面插了一段，位置变了也认得出来
        XCTAssertEqual(AnchorTable(parse("新段落\n\n一二三四五六七八九十全改了\n")).path(for: saved), [1])

        // 前一半改了就认不出来
        XCTAssertNil(AnchorTable(parse("一二三四五六七八九全改了好多\n\n别的段落\n")).path(for: saved))
    }

    func testRelaxedPassNeedsTheSameOrdinal() throws {
        let saved = try XCTUnwrap(AnchorTable(parse("一二三四五六七八九十原来的\n")).anchor(for: [0]))
        // 序号不一样的不认
        XCTAssertNil(AnchorTable(parse("一二三四五六七八九十原来的\n")).path(for: anchor(saved.text, 1)))
        XCTAssertNil(AnchorTable(parse("一二三四五六七八九十改过了\n")).path(for: anchor(saved.text, 1)))
        // 同一个键有几个候选时，取走读顺序里最前面的那个
        XCTAssertEqual(AnchorTable(parse("一二三四五六七八九十甲\n\n一二三四五六七八九十乙\n")).path(for: saved), [0])
    }

    func testShortAnchorTextIsNotRelaxed() throws {
        let short = try XCTUnwrap(AnchorTable(parse("词\n\n别的\n")).anchor(for: [0]))
        XCTAssertEqual(short.text, "词")
        // 不足 2 个字符：改了就是认不出来
        XCTAssertNil(AnchorTable(parse("字\n\n别的\n")).path(for: short))
        // 完全一样的照旧
        XCTAssertEqual(AnchorTable(parse("新段\n\n词\n\n别的\n")).path(for: short), [1])

        // 不足 10 个字符的，有什么就比什么：多一个字也不认
        let nine = try XCTUnwrap(AnchorTable(parse("一二三四五六七八九\n")).anchor(for: [0]))
        XCTAssertEqual(nine.text.count, 9)
        XCTAssertNil(AnchorTable(parse("一二三四五六七八九十\n")).path(for: nine))
        // 正好 10 个字符的，后面加字还认得
        let ten = try XCTUnwrap(AnchorTable(parse("一二三四五六七八九十\n")).anchor(for: [0]))
        XCTAssertEqual(AnchorTable(parse("一二三四五六七八九十十一\n")).path(for: ten), [0])
    }

    func testUnknownPathsAndAnchorsGiveNil() {
        let table = AnchorTable(parse("# 标题\n\n段落\n"))
        XCTAssertNil(table.anchor(for: [2]))
        XCTAssertNil(table.anchor(for: [1, 0]))
        XCTAssertNil(table.section(at: [2]))
        XCTAssertNil(table.path(for: anchor("不存在")))
        XCTAssertNil(table.path(for: anchor("段落", 1)))
        XCTAssertNil(table.path(for: anchor("")))
    }

    // MARK: - 章节

    private let sections = """
    第一篇之前，还没有标题。

    # 一

    一的段落

    ## 二

    二的段落

    > 引用里的段落

    > [!note] 提示
    > 提示里的段落

    # 三

    - 项一
      > ### 列表里引用里的标题
      > 标题后面的段落
    - 项二
    """

    func testSectionBeforeTheFirstHeadingIsNil() {
        XCTAssertNil(AnchorTable(parse(sections)).section(at: [0]))
        XCTAssertNil(AnchorTable(document([.paragraph([.text("没有标题")])])).section(at: [0]))
    }

    func testSectionIsTheNearestPrecedingHeading() {
        let table = AnchorTable(parse(sections))
        // 标题自己就是自己
        XCTAssertEqual(table.section(at: [1]), [1])
        XCTAssertEqual(table.section(at: [3]), [3])
        // 各自归最近的那个标题：二级标题后面的是二级的
        XCTAssertEqual(table.section(at: [2]), [1])
        XCTAssertEqual(table.section(at: [4]), [3])
        // 引用、提示框和它们里面的块
        XCTAssertEqual(table.section(at: [5]), [3])
        XCTAssertEqual(table.section(at: [5, 0]), [3])
        XCTAssertEqual(table.section(at: [6]), [3])
        XCTAssertEqual(table.section(at: [6, 0]), [3])
        // 三下面的列表、列表项和项里的块
        XCTAssertEqual(table.section(at: [7]), [7])
        XCTAssertEqual(table.section(at: [8]), [7])
        XCTAssertEqual(table.section(at: [8, 0, 0]), [7])
        XCTAssertEqual(table.section(at: [8, 0, 1]), [7])
        // 列表里引用里的标题也算：它是自己，它后面的段落归它
        XCTAssertEqual(table.section(at: [8, 0, 1, 0]), [8, 0, 1, 0])
        XCTAssertEqual(table.section(at: [8, 0, 1, 1]), [8, 0, 1, 0])
        // 按出现顺序，走读时它最近的标题就是那个，哪怕还在上一项里
        XCTAssertEqual(table.section(at: [8, 1, 0]), [8, 0, 1, 0])
    }

    // MARK: - ReadingPosition

    func testReadingPositionRoundTripsThroughJSON() throws {
        let savedAt = Date(timeIntervalSince1970: 1_700_000_000)
        let position = ReadingPosition(anchor: anchor("开头", 2), offset: -12.5, fraction: 0.25, savedAt: savedAt)
        let data = try JSONEncoder().encode(position)
        XCTAssertEqual(try JSONDecoder().decode(ReadingPosition.self, from: data), position)

        // 日期按默认的编法：从参考日期起的秒数
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let anchorJSON = try XCTUnwrap(json["anchor"] as? [String: Any])
        XCTAssertEqual(anchorJSON["text"] as? String, "开头")
        XCTAssertEqual(anchorJSON["ordinal"] as? Int, 2)
        XCTAssertEqual(json["offset"] as? Double, -12.5)
        XCTAssertEqual(json["fraction"] as? Double, 0.25)
        XCTAssertEqual(json["savedAt"] as? Double, savedAt.timeIntervalSinceReferenceDate)

        let handWritten = #"{"anchor":{"text":"开头","ordinal":2},"offset":-12.5,"fraction":0.25,"savedAt":0}"#
        let decoded = try JSONDecoder().decode(ReadingPosition.self, from: try XCTUnwrap(handWritten.data(using: .utf8)))
        XCTAssertEqual(decoded, ReadingPosition(anchor: anchor("开头", 2), offset: -12.5, fraction: 0.25, savedAt: Date(timeIntervalSinceReferenceDate: 0)))
    }

    func testReadingPositionDefaultsSavedAtToNow() {
        let before = Date()
        let position = ReadingPosition(anchor: anchor(""), offset: 0, fraction: 0)
        XCTAssertGreaterThanOrEqual(position.savedAt, before)
        XCTAssertLessThan(position.savedAt.timeIntervalSince(before), 5)
        XCTAssertEqual(position.anchor, anchor(""))
    }

    // MARK: - 大文档

    func testLookupsOnADocumentWithThousandsOfBlocks() throws {
        let blocks = (0..<3000).map { MarkdownBlock.paragraph([.text("第\($0)块，内容各不相同")]) }
        let table = AnchorTable(document(blocks))
        XCTAssertEqual(try XCTUnwrap(table.anchor(for: [2999])), anchor("第2999块，内容各不相同"))
        XCTAssertEqual(table.path(for: anchor("第1500块，内容各不相同")), [1500])
        XCTAssertNil(table.section(at: [1500]))
        for path in [[0], [1499], [1500], [2999]] {
            XCTAssertEqual(table.path(for: try XCTUnwrap(table.anchor(for: path))), path)
        }
    }
}
