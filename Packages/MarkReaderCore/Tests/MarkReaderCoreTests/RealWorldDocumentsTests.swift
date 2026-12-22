import XCTest
@testable import MarkReaderCore

/// 四类来源各一份真实风格的文档：结构符合预期，源文件里的标记不漏进正文
final class RealWorldDocumentsTests: XCTestCase {
    // MARK: 笔记软件导出

    func testNotesExport() {
        let document = MarkdownParser.parse(#"""
        ---
        title: 周报 2026-W51
        tags: [工作, 周报]
        date: 2026-12-18
        ---

        # 周报 2026-W51

        ## 本周完成

        - [x] 解析器换成了 swift-markdown
        - [ ] 进度按位置记忆
          - 先定定位单元
        - 与设计同学过了排版稿

        > [!note] 下周计划
        > 把搜索的高亮做完

        相关笔记：[[2026-W50 周报]]、[[路线图]]

        ### 数据

        | 指标 | 本周 | 上周 |
        | ---: | ---: | ---: |
        | 崩溃率 | 0.1% | 0.2% |

        ![架构图](attachments/arch.png)
        """#)

        XCTAssertEqual(document.metadata.title, "周报 2026-W51")
        XCTAssertEqual(document.outline.map(\.id), ["周报-2026-w51", "本周完成", "数据"])
        guard hasBlockCount(8, in: document) else { return }

        guard case .list(.unordered, _, let items) = document.blocks[2] else { return XCTFail("\(document.blocks[2])") }
        XCTAssertEqual(items.map(\.checkbox), [true, false, nil])
        XCTAssertEqual(items[1].blocks.count, 2, "第二项带着子列表")

        // 提示框：标题在标记那一行的后面，正文是第一块
        XCTAssertEqual(document.blocks[3], .callout(MarkdownCallout(
            type: "note", title: "下周计划", folding: .fixed, children: [.paragraph([.text("把搜索的高亮做完")])])))
        // 双链认出来了，没写显示文字的 children 为空
        XCTAssertEqual(document.blocks[4], .paragraph([
            .text("相关笔记："), .wikilink(target: "2026-W50 周报", children: []), .text("、"), .wikilink(target: "路线图", children: []),
        ]))

        guard case .table(let table) = document.blocks[6] else { return XCTFail("\(document.blocks[6])") }
        XCTAssertEqual(table.alignments, [.trailing, .trailing, .trailing])
        XCTAssertEqual(table.body, [[[.text("崩溃率")], [.text("0.1%")], [.text("0.2%")]]])
        XCTAssertEqual(document.blocks[7], .paragraph([.image(source: "attachments/arch.png", alt: "架构图")]))
        assertNoSourceMarkersLeak(document)
    }

    // MARK: 项目文档

    func testProjectReadme() {
        let document = MarkdownParser.parse(#"""
        # ReaMD

        [![License](https://img.shields.io/badge/license-blue)](LICENSE-APP)

        ## 安装

        1. 克隆仓库
        2. 生成工程
        3. 打开工程

        ```bash
        git clone git@github.com:FAKE0704/ReaMD.git
        xcodegen
        ```

        - [x] 渲染
        - [ ] 导出

        脚注这样写[^1]。

        [^1]: 这里是脚注。

        <!-- 构建说明，不显示 -->
        """#)
        guard hasBlockCount(8, in: document) else { return }

        // 徽章是「链接里套图片」
        XCTAssertEqual(document.blocks[1], .paragraph([
            .link(destination: "LICENSE-APP", children: [.image(source: "https://img.shields.io/badge/license-blue", alt: "License")]),
        ]))
        guard case .list(.ordered(let start, "."), true, let steps) = document.blocks[3] else { return XCTFail("\(document.blocks[3])") }
        XCTAssertEqual(start, 1)
        XCTAssertEqual(steps.map { $0.blocks[0].plainText }, ["克隆仓库", "生成工程", "打开工程"])
        XCTAssertEqual(document.blocks[4], .code(language: "bash", code: "git clone git@github.com:FAKE0704/ReaMD.git\nxcodegen"))
        guard case .list(.unordered, _, let tasks) = document.blocks[5] else { return XCTFail("\(document.blocks[5])") }
        XCTAssertEqual(tasks.map(\.checkbox), [true, false])

        // 脚注不在规范里：引用处和定义处都照原文显示，各是一个段落
        XCTAssertEqual(document.blocks[6].plainText, "脚注这样写[^1]。")
        XCTAssertEqual(document.blocks[7].plainText, "[^1]: 这里是脚注。")
        XCTAssertEqual(document.blocks.count, 8, "只剩注释的 HTML 块不进结果")
        assertNoSourceMarkersLeak(document)
    }

    // MARK: AI 对话导出

    func testChatExport() {
        let document = MarkdownParser.parse(#"""
        ## 方案对比

        总体判断：**先换解析器**。

        1. **手写解析器**
           - 优点：零依赖
           - 缺点：要一直追着补
        2. **swift-markdown**
           - 优点：一劳永逸

        | 维度 | 手写 | swift-markdown |
        | :--- | :---: | ---: |
        | 体积 | 小 | 中 |

        ### 结论

        8. 第八步
        9. 第九步
        10. 第十步
        """#)

        XCTAssertEqual(document.outline.map(\.id), ["方案对比", "结论"])
        guard hasBlockCount(6, in: document) else { return }
        XCTAssertEqual(document.blocks[1], .paragraph([.text("总体判断："), .strong([.text("先换解析器")]), .text("。")]))

        guard case .list(.ordered(1, "."), true, let options) = document.blocks[2] else { return XCTFail("\(document.blocks[2])") }
        XCTAssertEqual(options.map { $0.blocks[0].plainText }, ["手写解析器", "swift-markdown"])
        XCTAssertEqual(options.map { $0.blocks.count }, [2, 2], "每个方案下面挂着子列表")
        guard case .table(let table) = document.blocks[3],
              case .list(.ordered(8, "."), true, let steps) = document.blocks[5] else { return XCTFail("\(document.blocks)") }
        XCTAssertEqual(table.alignments, [.leading, .center, .trailing])
        XCTAssertEqual(steps.map { $0.blocks[0].plainText }, ["第八步", "第九步", "第十步"])
        assertNoSourceMarkersLeak(document)
    }

    // MARK: 长文

    func testLongFormArticle() {
        let document = MarkdownParser.parse(#"""
        # 山间记事

        天还没亮透，山路上已经有人走了。
        他背着竹篓，走得不快，
        脚下的碎石偶尔响一声。

        > 走远路的人，先要认得脚下的路。
        > 这话是他父亲说的。

        走到半山，他停下来歇脚，*忽然*想起一件事：
        出门时忘了关窗。
        """#)

        // 硬换行的中文稿：行与行之间不留空格
        XCTAssertEqual(document.blocks, [
            .heading(level: 1, id: "山间记事", inlines: [.text("山间记事")]),
            .paragraph([.text("天还没亮透，山路上已经有人走了。他背着竹篓，走得不快，脚下的碎石偶尔响一声。")]),
            .quote([.paragraph([.text("走远路的人，先要认得脚下的路。这话是他父亲说的。")])]),
            .paragraph([.text("走到半山，他停下来歇脚，"), .emphasis([.text("忽然")]), .text("想起一件事：出门时忘了关窗。")]),
        ])
        assertNoSourceMarkersLeak(document)
    }

    // MARK: 辅助

    /// 先确认块数再按下标取，结构不对时报错而不是直接崩
    private func hasBlockCount(_ count: Int, in document: ParsedDocument) -> Bool {
        guard document.blocks.count == count else {
            XCTFail("应有 \(count) 个块: \(document.blocks)")
            return false
        }
        return true
    }

    /// 源文件里的标记不该漏进正文
    private func assertNoSourceMarkersLeak(_ document: ParsedDocument) {
        for unit in document.textUnits {
            for marker in ["```", "|---", "\n| ", "- [", "]("] where unit.text.contains(marker) {
                XCTFail("「\(unit.id)」里漏出了源文件标记 \(marker.debugDescription): \(unit.text.prefix(60))")
            }
        }
    }
}
