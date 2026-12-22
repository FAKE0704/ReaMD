import XCTest
@testable import MarkReaderCore

/// 数学公式：`$…$` 行内，`$$…$$` 独占一行。规则照 Obsidian 的阅读视图（见 `MathScanner`）。
final class MathTests: XCTestCase {
    private func parse(_ source: String, rendersMath: ((String) -> Bool)? = nil) -> ParsedDocument {
        MarkdownParser.parse(source, rendersMath: rendersMath)
    }

    /// 整篇只有一个段落时，取它的行内内容
    private func inlines(_ source: String) -> [InlineNode] {
        let blocks = parse(source).blocks
        guard blocks.count == 1, case .paragraph(let nodes) = blocks[0] else {
            XCTFail("应是单个段落: \(blocks)")
            return []
        }
        return nodes
    }

    // MARK: 基本写法

    func testInlineAndDisplay() {
        XCTAssertEqual(inlines("质量 $m$ 与 $$E=mc^2$$ 能量"), [
            .text("质量 "), .math(latex: "m", display: false), .text(" 与 "),
            .math(latex: "E=mc^2", display: true), .text(" 能量"),
        ])
    }

    /// 定界符里侧两头的空白不进公式
    func testSurroundingWhitespaceIsTrimmed() {
        XCTAssertEqual(inlines("质量  $m$  守恒"), [.text("质量  "), .math(latex: "m", display: false), .text("  守恒")])
        XCTAssertEqual(inlines("$$\n  x^2\n$$"), [.math(latex: "x^2", display: true)])
    }

    func testDisplayBlockKeepsItsLines() {
        let source = "$$\n\\begin{aligned}\na &= b \\\\\nc &= d\n\\end{aligned}\n$$"
        XCTAssertEqual(inlines(source), [.math(latex: "\\begin{aligned}\na &= b \\\\\nc &= d\n\\end{aligned}", display: true)])
    }

    func testDisplayBlockThatInterruptsAParagraph() {
        let source = "前面的文字。\n$$\nx^2\n$$\n后面的文字。"
        // 公式块前后的换行在公式外面，照常落成空格
        XCTAssertEqual(parse(source).blocks, [.paragraph([
            .text("前面的文字。 "), .math(latex: "x^2", display: true), .text(" 后面的文字。"),
        ])])
    }

    /// 行首独占一行的 `$$` 另起一块公式：前面没配上的 `$` 找不到结尾，不会越过它、把它吞成行内公式。
    /// 12-21 在创始人的笔记里碰到的：`We assume $C $ is …`（结尾前多了个空格，不成公式）后面跟着整块的
    /// `$$\n…\n$$`，公式被吞成了行内的，结尾还落下一个 `$`。Obsidian 里 `$C $` 原样显示，公式照常独占一行。
    func testUnclosedInlineOpenerDoesNotSwallowBlockFormulaOnItsOwnLine() {
        let source = "> 引用 $C $ 是曲线。\n$$\nx^2\n$$\n"
        XCTAssertEqual(parse(source).blocks, [
            .quote([.paragraph([.text("引用 $C $ 是曲线。 "), .math(latex: "x^2", display: true)])]),
        ])
    }

    /// 引用段落的懒续行上，行首独占一行的 `$$` 照样是公式：引擎把这种行的列号报成带着 `>` 的宽度，
    /// 从报的位置对不上全文，只对得上行尾的一个字符。12-21 在 Hoeffding 笔记上碰到的：
    /// `>… s.t. $` 的下一行起是没写 `>` 的 `$$` 块，两块公式全被当成了原文。
    func testDisplayBlockOnALazyContinuationLineOfAQuote() {
        let source = """
        >**Hoeffding Inequality**
        >Let $Y_1$ be observations s.t. $
        $$
        \\mathbf{E}[Y_i]=0
        $$
        Then
        $$
        \\forall t
        $$
        """
        XCTAssertEqual(parse(source).blocks, [.quote([.paragraph([
            .strong([.text("Hoeffding Inequality")]), .text(" Let "),
            .math(latex: "Y_1", display: false), .text(" be observations s.t. $ "),
            .math(latex: "\\mathbf{E}[Y_i]=0", display: true), .text(" Then "),
            .math(latex: "\\forall t", display: true),
        ])])])
    }

    // MARK: 定界符的规矩

    func testEscapedDollarIsNotADelimiter() {
        XCTAssertEqual(inlines("\\$100 和 \\$200"), [.text("$100 和 $200")])
        XCTAssertEqual(inlines("\\$x$ 是文字"), [.text("$x$ 是文字")])
        // 转义出来的反斜杠后面照常认
        XCTAssertEqual(inlines("\\\\$x$"), [.text("\\"), .math(latex: "x", display: false)])
    }

    func testInlineMathCannotStartWithSpaceOrTab() {
        XCTAssertEqual(inlines("要 $ x$ 元"), [.text("要 $ x$ 元")])
        XCTAssertEqual(inlines("要 $\tx$ 元"), [.text("要 $\tx$ 元")])
    }

    func testInlineMathCannotEndWithSpaceOrTab() {
        XCTAssertEqual(inlines("要 $x $ 元"), [.text("要 $x $ 元")])
        XCTAssertEqual(inlines("要 $x\t$ 元"), [.text("要 $x\t$ 元")])
    }

    func testInlineMathCannotBeFollowedByADigit() {
        // 美元号后面紧跟数字：是钱，不是公式
        XCTAssertEqual(inlines("US$5 and AU$10"), [.text("US$5 and AU$10")])
        XCTAssertEqual(inlines("要 $100、$200 才够"), [.text("要 $100、$200 才够")])
        // 后面不是数字就还是公式，和 Obsidian 一样
        XCTAssertEqual(inlines("US$5 and AU$ 元"), [.text("US"), .math(latex: "5 and AU", display: false), .text(" 元")])
    }

    func testDisplayMathHasNoWhitespaceRules() {
        XCTAssertEqual(inlines("$$ x $$"), [.math(latex: "x", display: true)])
        XCTAssertEqual(inlines("$$x$$2"), [.math(latex: "x", display: true), .text("2")])
        // 行内公式两头贴着空格就不是公式，和 Obsidian 一样：`$ x^2 $` 照原文显示
        XCTAssertEqual(inlines("$ x^2 $"), [.text("$ x^2 $")])
    }

    func testUnclosedOrEmptyStaysLiteral() {
        XCTAssertEqual(inlines("花了 $5"), [.text("花了 $5")])
        XCTAssertEqual(inlines("花了 $$5"), [.text("花了 $$5")])
        XCTAssertEqual(inlines("$$$"), [.text("$$$")])
        XCTAssertEqual(inlines("$$\n$$"), [.text("$$ $$")])
        XCTAssertEqual(inlines("a $ $ b"), [.text("a $ $ b")])
    }

    func testUnmatchedDisplayOpenerDoesNotHideInlineMathAfterIt() {
        // `$$` 没有配对的 `$$`，第二个 `$` 和后面的 `$` 配成行内公式
        XCTAssertEqual(inlines("$$x$ y$"), [.text("$"), .math(latex: "x", display: false), .text(" y$")])
    }

    func testEmptyInlineMathIsNotMath() {
        XCTAssertEqual(inlines("a $$ b"), [.text("a $$ b")])
    }

    func testDollarsInsideMath() {
        XCTAssertEqual(inlines("$$a$b$$"), [.math(latex: "a$b", display: true)])
        XCTAssertEqual(inlines("$a$$b$"), [.math(latex: "a", display: false), .math(latex: "b", display: false)])
        XCTAssertEqual(inlines("$a\\$$"), [.math(latex: "a\\$", display: false)])
    }

    func testInlineMathCanSpanLines() {
        let source = "其中 $a\nb$ 是系数"
        XCTAssertEqual(parse(source).blocks, [.paragraph([.text("其中 "), .math(latex: "a\nb", display: false), .text(" 是系数")])])
    }

    func testEntityEncodedDollarIsNotADelimiter() {
        XCTAssertEqual(inlines("&#36;x&#36;"), [.text("$x$")])
    }

    func testBareURLWinsOverMath() {
        XCTAssertEqual(inlines("接口 https://example.com/?a=${x}&b=${y} 返回"), [
            .text("接口 https://example.com/?a=${x}&b=${y} 返回"),
        ])
        // 网址到空白为止
        XCTAssertEqual(inlines("https://example.com/ $x$"), [.text("https://example.com/ "), .math(latex: "x", display: false)])
    }

    // MARK: 内容是原文

    /// 引擎把公式里的 `*`、`_`、反引号、尖括号、方括号当成格式，公式里的内容回源文件取，一个字不变
    func testSourceIsKeptWhereTheEngineSeesFormatting() {
        XCTAssertEqual(inlines("$a*b*c$"), [.math(latex: "a*b*c", display: false)])
        XCTAssertEqual(inlines("$a**b**c$"), [.math(latex: "a**b**c", display: false)])
        XCTAssertEqual(inlines("$_a b_$"), [.math(latex: "_a b_", display: false)])
        XCTAssertEqual(inlines("$a ~~b~~ c$"), [.math(latex: "a ~~b~~ c", display: false)])
        XCTAssertEqual(inlines("$a `b` c$"), [.math(latex: "a `b` c", display: false)])
        XCTAssertEqual(inlines("$a<b>c$"), [.math(latex: "a<b>c", display: false)])
        XCTAssertEqual(inlines("$[x](y)$"), [.math(latex: "[x](y)", display: false)])
        XCTAssertEqual(inlines("$![图](a.png)$"), [.math(latex: "![图](a.png)", display: false)])
    }

    func testSourceIsKeptWhereTheEngineUnescapes() {
        XCTAssertEqual(inlines("$\\{x\\}$"), [.math(latex: "\\{x\\}", display: false)])
        XCTAssertEqual(inlines("$\\|x\\|_2$"), [.math(latex: "\\|x\\|_2", display: false)])
        XCTAssertEqual(inlines("$a\\,b\\;c\\!d$"), [.math(latex: "a\\,b\\;c\\!d", display: false)])
        XCTAssertEqual(inlines("$100\\%$"), [.math(latex: "100\\%", display: false)])
        // `\\` 在行尾是 LaTeX 的换行，不是给引擎看的转义
        XCTAssertEqual(inlines("$$\na \\\\\nb\n$$"), [.math(latex: "a \\\\\nb", display: true)])
    }

    func testWikilinkInsideMathIsSource() {
        XCTAssertEqual(inlines("$[[a]]$"), [.math(latex: "[[a]]", display: false)])
        XCTAssertEqual(inlines("[[双链]] $x$"), [.wikilink(target: "双链", children: []), .text(" "), .math(latex: "x", display: false)])
        // 目标里夹着公式的不是双链
        XCTAssertEqual(inlines("[[a$b$c]]"), [.text("[[a"), .math(latex: "b", display: false), .text("c]]")])
    }

    // MARK: 谁先出现谁赢

    func testCodeWinsWhenItComesFirst() {
        XCTAssertEqual(inlines("写 `$x$` 表示变量"), [.text("写 "), .code("$x$"), .text(" 表示变量")])
        XCTAssertEqual(inlines("写 ``$a`b$`` 表示变量"), [.text("写 "), .code("$a`b$"), .text(" 表示变量")])
    }

    func testMathWinsWhenItComesFirst() {
        XCTAssertEqual(inlines("$a `b` c$"), [.math(latex: "a `b` c", display: false)])
    }

    func testCodeBlocksWithDollarsStayCode() {
        let fenced = "```sh\necho \"$a\" \"$b\"\n```"
        XCTAssertEqual(parse(fenced).blocks, [.code(language: "sh", code: "echo \"$a\" \"$b\"")])
        let indented = "说明：\n\n    echo \"$a\" \"$b\""
        XCTAssertEqual(parse(indented).blocks.last, .code(language: nil, code: "echo \"$a\" \"$b\""))
    }

    /// 公式和格式撞在一起时，谁的定界符先出现谁赢，和 Obsidian 一样
    func testWhicheverComesFirstWins() {
        // 公式先出现：斜体的开头落在公式里，包不住了，后面的内容不再是斜体
        XCTAssertEqual(inlines("$a *b$ c*"), [.math(latex: "a *b", display: false), .text(" c")])
        // 格式先出现：在它里面开头、到外面才结尾的 `$` 不算公式
        XCTAssertEqual(inlines("*a $b* c$"), [.emphasis([.text("a $b")]), .text(" c$")])
        XCTAssertEqual(inlines("*see $x* and $y$"), [.emphasis([.text("see $x")]), .text(" and "), .math(latex: "y", display: false)])
        XCTAssertEqual(inlines("[see $x*](u) and $y$"), [
            .link(destination: "u", children: [.text("see $x*")]), .text(" and "), .math(latex: "y", display: false),
        ])
        // 引擎把两个公式里的下划线配成了一对斜体。第一个公式先把斜体的开头吃了，斜体赢不了第二个
        XCTAssertEqual(inlines("$_1$ 和 $1_$"), [
            .math(latex: "_1", display: false), .text(" 和 "), .math(latex: "1_", display: false),
        ])
    }

    func testMathInsideFormattingAndLinks() {
        XCTAssertEqual(inlines("**$x$**"), [.strong([.math(latex: "x", display: false)])])
        XCTAssertEqual(inlines("[$x$](https://example.com)"), [
            .link(destination: "https://example.com", children: [.math(latex: "x", display: false)]),
        ])
        // 套在格式里的 `$$…$$` 跟着文字排，不单独占一块
        XCTAssertEqual(inlines("**$$x$$**").inlineRuns, [.text([.strong([.math(latex: "x", display: true)])])])
    }

    // MARK: 各类块里

    func testInHeadingsListsQuotesAndCallouts() {
        // 锚点和公式没被认出来时的一样，`[[笔记#标题]]` 不会断
        XCTAssertEqual(parse("## 关于 $x^2$ 的推导").blocks, [.heading(level: 2, id: "关于-x2-的推导", inlines: [
            .text("关于 "), .math(latex: "x^2", display: false), .text(" 的推导"),
        ])])
        XCTAssertEqual(parse("- 一行 $a$\n- 第二行\n  $$\n  b\n  $$").blocks, [
            .list(.unordered, tight: true, items: [
                ListItem(checkbox: nil, blocks: [.paragraph([.text("一行 "), .math(latex: "a", display: false)])]),
                ListItem(checkbox: nil, blocks: [.paragraph([.text("第二行 "), .math(latex: "b", display: true)])]),
            ]),
        ])
        XCTAssertEqual(parse("> 引用 $a$\n> $$\n> b \\\\\n> c\n> $$").blocks, [
            .quote([.paragraph([.text("引用 "), .math(latex: "a", display: false), .text(" "), .math(latex: "b \\\\\nc", display: true)])]),
        ])
        let callout = parse("> [!note] 标题 $x$\n> 内容 $y$").blocks
        XCTAssertEqual(callout, [.callout(MarkdownCallout(type: "note", title: "标题 $x$", folding: .fixed, children: [
            .paragraph([.text("内容 "), .math(latex: "y", display: false)]),
        ]))])
    }

    func testInTableCells() {
        let source = "| 记号 | 含义 |\n|---|---|\n| $\\|x\\|$ | 范数 $x_i$ |"
        XCTAssertEqual(parse(source).blocks, [.table(MarkdownTable(
            alignments: [.leading, .leading],
            head: [[.text("记号")], [.text("含义")]],
            body: [[[.math(latex: "|x|", display: false)], [.text("范数 "), .math(latex: "x_i", display: false)]]]))])
    }

    func testImageAltStaysPlainText() {
        XCTAssertEqual(inlines("![图里的 $x$](a.png) 后面 $y$"), [
            .image(source: "a.png", alt: "图里的 $x$"), .text(" 后面 "), .math(latex: "y", display: false),
        ])
    }

    // MARK: 纯文字、搜索

    func testPlainTextHasOnePlaceholderPerFormula() {
        XCTAssertEqual(inlines("质量 $m$ 与 $$E=mc^2$$ 能量").plainText, "质量 \u{FFFC} 与 \u{FFFC} 能量")
        XCTAssertEqual([InlineNode.math(latex: "x", display: true)].plainText, "\u{FFFC}")
        XCTAssertEqual([InlineNode.math(latex: "x", display: false)].containsImage, false)
    }

    func testReadableTextWritesTheSource() {
        XCTAssertEqual(inlines("质量 $m$ 与 **$$E=mc^2$$** 能量").readableText, "质量 $m$ 与 $$E=mc^2$$ 能量")
        XCTAssertEqual(parse("## $x$").outline.map(\.text), ["$x$"])
    }

    /// 独占一行的公式单独成一块；公式里面的字搜不到，前后的字照常
    func testDisplayMathSplitsRunsAndIsNotSearched() {
        XCTAssertEqual(inlines("前 $$x$$ 后").inlineRuns, [.text([.text("前 ")]), .math(latex: "x"), .text([.text(" 后")])])
        XCTAssertEqual(inlines("$$x$$").inlineRuns, [.math(latex: "x")])

        let document = parse("前 alpha $alpha$ 后 alpha")
        XCTAssertEqual(document.search("alpha").count, 2)
        XCTAssertEqual(document.textUnits.map(\.text), ["前 alpha \u{FFFC} 后 alpha"])
    }

    // MARK: 引擎报的位置不准的时候

    /// 公式的定界符要回源文件定位，可引擎给的行内位置有三种不准（见 `SourceLines.alignment`）。库里真有一篇是第一种，
    /// 头一回在整个库上跑就崩在这儿。
    func testDelimitersAreFoundWhereTheEngineMisreportsPositions() {
        // 引用里没写 `>` 的续行：引擎把起点往右偏了前缀那么宽
        XCTAssertEqual(parse("> 条件 $a$\n$$\nb\n$$").blocks, [
            .quote([.paragraph([.text("条件 "), .math(latex: "a", display: false), .text(" "), .math(latex: "b", display: true)])]),
        ])
        // 行首的空白不进文字节点，引擎报的起点落在行首上
        XCTAssertEqual(parse("$$\n   x^2 + y^2\n   $$").blocks, [.paragraph([.math(latex: "x^2 + y^2", display: true)])])
        // 反斜杠硬换行后面那一行，引擎把行号报成了上一行
        XCTAssertEqual(parse("第一行\\\n$x$ 第二行").blocks, [
            .paragraph([.text("第一行"), .lineBreak, .math(latex: "x", display: false), .text(" 第二行")]),
        ])
    }

    /// 转义出来的字符也是这么找的：缩进的续行开头的 `\[` 不再被当成双链的开头
    func testEscapesOnIndentedContinuationLines() {
        XCTAssertEqual(parse("- 文字\n  \\[[x]] 后面").blocks, [
            .list(.unordered, tight: true, items: [ListItem(checkbox: nil, blocks: [
                .paragraph([.text("文字 [[x]] 后面")]),
            ])]),
        ])
    }

    // MARK: 画不出来的

    func testUnrenderableMathStaysLiteral() {
        let document = parse("$a$ 和 $\\unknownmacro{b}$", rendersMath: { !$0.contains("unknown") })
        XCTAssertEqual(document.blocks, [.paragraph([.math(latex: "a", display: false), .text(" 和 $\\unknownmacro{b}$")])])
        // 照原文当文字：引擎照常把里面的格式认出来
        XCTAssertEqual(parse("$a*b*c$", rendersMath: { _ in false }).blocks, [
            .paragraph([.text("$a"), .emphasis([.text("b")]), .text("c$")]),
        ])
        XCTAssertEqual(parse("$x$", rendersMath: { _ in false }).search("$x$").count, 1)
    }
}
