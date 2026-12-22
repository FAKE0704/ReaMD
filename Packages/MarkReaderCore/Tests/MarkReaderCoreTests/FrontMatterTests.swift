import XCTest
@testable import MarkReaderCore

/// 信息头里的 tags 和 aliases
final class FrontMatterTests: XCTestCase {
    private func metadata(_ body: String) -> DocumentMetadata {
        MarkdownParser.parse("---\n\(body)\n---\n\n正文\n").metadata
    }
    private func tags(_ body: String) -> [String] { metadata(body).tags }
    private func aliases(_ body: String) -> [String] { metadata(body).aliases }

    // MARK: 各种写法

    func testFlowSequence() {
        XCTAssertEqual(tags("tags: [a, b]"), ["a", "b"])
        XCTAssertEqual(tags("tags: [a]"), ["a"])
        XCTAssertEqual(tags("tags: []"), [])
        XCTAssertEqual(tags("tags: [a, ]"), ["a"])
        // 嵌套的拍平
        XCTAssertEqual(tags("tags: [[a, b], c]"), ["a", "b", "c"])
        // 括号跨行也认
        XCTAssertEqual(tags("tags: [\n  a,\n  b\n ]"), ["a", "b"])
        XCTAssertEqual(aliases("aliases: [一, 二]"), ["一", "二"])
    }

    func testBlockSequence() {
        XCTAssertEqual(tags("tags:\n  - a\n  - b"), ["a", "b"])
        // 不缩进、缩进多深都行
        XCTAssertEqual(tags("tags:\n- a\n- b"), ["a", "b"])
        XCTAssertEqual(tags("tags:\n    - a\n    - b"), ["a", "b"])
        // 块里再写流式序列、再嵌一层 `- `，都拍平
        XCTAssertEqual(tags("tags:\n  - [a, b]\n  - c"), ["a", "b", "c"])
        XCTAssertEqual(tags("tags:\n  - - a\n  - b"), ["a", "b"])
        XCTAssertEqual(aliases("aliases:\n  - 别名\n  - another"), ["别名", "another"])
        // 键后面还有别的键，序列到那里为止
        XCTAssertEqual(metadata("tags:\n  - a\n  - b\ntitle: 标题\naliases:\n  - 别名"), DocumentMetadata(
            title: "标题", tags: ["a", "b"], aliases: ["别名"], frontMatter: "tags:\n  - a\n  - b\ntitle: 标题\naliases:\n  - 别名"))
    }

    func testScalar() {
        XCTAssertEqual(tags("tags: a"), ["a"])
        XCTAssertEqual(tags("tags: 中文"), ["中文"])
        XCTAssertEqual(aliases("aliases: 别名"), ["别名"])
    }

    func testQuotedItems() {
        XCTAssertEqual(tags("tags: [\"带 空格\", 'It''s', \"a, b\"]"), ["带 空格", "It's", "a, b"])
        XCTAssertEqual(tags("tags:\n  - \"带 空格\"\n  - 'It''s'"), ["带 空格", "It's"])
        XCTAssertEqual(tags("tags: \"带 空格\""), ["带 空格"])
    }

    func testCommentsAreDropped() {
        XCTAssertEqual(tags("tags: [a, b] # 注释"), ["a", "b"])
        XCTAssertEqual(tags("tags:\n  - a # 注释\n  - b"), ["a", "b"])
    }

    func testHashIsStrippedFromTags() {
        XCTAssertEqual(tags("tags: [#a, b]"), ["a", "b"])
        XCTAssertEqual(tags("tags:\n  - #a\n  - b"), ["a", "b"])
        XCTAssertEqual(tags("tags: \"#a\""), ["a"])
        // `#` 后面跟着空格是注释
        XCTAssertEqual(tags("tags: # 注释"), [])
        XCTAssertEqual(tags("tags: [# 注释, a]"), ["a"])
    }

    func testChineseAndNestedTags() {
        XCTAssertEqual(tags("tags: [中文, 父/子, 标签-1, 标签_2]"), ["中文", "父/子", "标签-1", "标签_2"])
    }

    func testSingularKeysAreAcceptedAfterPluralOnes() {
        XCTAssertEqual(tags("tag: [a]"), ["a"])
        XCTAssertEqual(aliases("alias: [a]"), ["a"])
        // 两个都有时以复数为准
        XCTAssertEqual(tags("tag: [x]\ntags: [a]"), ["a"])
    }

    // MARK: 解析不了的情况

    func testJunkYieldsNothing() {
        XCTAssertEqual(tags("tags: {a: 1}"), [])
        XCTAssertEqual(tags("tags: &anchor x"), [])
        XCTAssertEqual(tags("tags: >\n  块标量"), [])
        XCTAssertEqual(tags("tags: [a, b"), [])
        XCTAssertEqual(tags("tags: [a, [b]"), [])
        XCTAssertEqual(tags("tags:\n  a: 1"), [])
        XCTAssertEqual(tags("tags:"), [])
    }

    func testAbsentKeysAndNoFrontMatter() {
        XCTAssertEqual(tags("title: 标题\ndate: 2026-12-18"), [])
        XCTAssertEqual(aliases("title: 标题"), [])
        let plain = MarkdownParser.parse("正文\n").metadata
        XCTAssertEqual(plain.tags, [])
        XCTAssertEqual(plain.aliases, [])
        // 以分割线开头的普通文章不是信息头，自然也没有 tags、aliases
        XCTAssertEqual(MarkdownParser.parse("---\n\n这是一段普通的话。\n\n---\n").metadata, .empty)
    }
    // MARK: 只读信息头

    func testReadingOnlyTheMetadataMatchesAParse() {
        let source = "---\ntitle: 标题\ntags: [a, b]\naliases: [别名甲, 别名乙]\n---\n\n# 不是标题\n\n正文\n"
        XCTAssertEqual(DocumentMetadata.read(from: source), MarkdownParser.parse(source).metadata)
        XCTAssertEqual(DocumentMetadata.read(from: source).aliases, ["别名甲", "别名乙"])
    }

    func testReadingMetadataWithoutFrontMatterGivesEmpty() {
        XCTAssertEqual(DocumentMetadata.read(from: "# 标题\n\n正文\n"), .empty)
        XCTAssertEqual(DocumentMetadata.read(from: "\u{FEFF}---\r\ntitle: 首页\r\n---\r\n正文"), .init(title: "首页", frontMatter: "title: 首页"))
    }
}
