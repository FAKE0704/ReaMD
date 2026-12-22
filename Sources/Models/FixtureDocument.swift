#if DEBUG
import Foundation

/// 调试样稿：用启动参数 `-reamd.fixture <name>` 直接打开，绕过书库（见 `ReaderDebugOptions`）。
///
/// - `all`：覆盖第 1 步支持的每一种块和行内写法，也用来截图。
/// - `long`：`all` 的正文重复 30 遍，超过 5 万字，用来看滚动性能。
struct FixtureDocument: Equatable {
    let name: String
    /// 文档名；阅读页优先用信息头里的 `title`
    let title: String
    let text: String

    static func named(_ name: String) -> FixtureDocument? {
        switch name {
        case "all": return FixtureDocument(name: name, title: "样稿 · 全部写法", text: Self.all)
        case "long": return FixtureDocument(name: name, title: "样稿 · 长文", text: Self.long)
        default: return nil
        }
    }

    /// 磁盘上的一份文档（`-reamd.file <path>`），用来看真实的文件
    static func open(path: String) -> FixtureDocument? {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
        let name = (path as NSString).lastPathComponent
        return FixtureDocument(name: path, title: name, text: text)
    }

    // MARK: - 文本

    private static let frontMatter = """
    ---
    title: 卡片盒笔记法：从读到写
    author: ReaMD 示例
    tags: [笔记法, 写作, 读书]
    ---

    """

    /// 行尾两个空格 = 硬换行
    private static let hardBreak = "  "

    private static let body: String = { """
    # 卡片盒笔记法：从读到写

    > 整理自 Sönke Ahrens 的 *How to Take Smart Notes*，以及 2026 年 12 月读书会的讨论。
    > 这份笔记用来演示 ReaMD 支持的各种写法，也可以当成一篇真正的读书笔记来读。

    读书时划线很容易，难的是把划线变成自己的话。Ahrens 的建议只有一条：
    **读完一段就合上书，用自己的话把它写下来。**\(FixtureDocument.hardBreak)
    写不下来，说明还没读懂；写得下来，一张卡片就诞生了。

    卡片盒（Zettelkasten，slip box）这个词来自德国社会学家 Niklas Luhmann，
    他一生写了 70 多本书、400 多篇论文，
    秘诀是九万张互相引用的卡片。
    这一段在源文件里换了行：中文之间不会多出空格，
    英文 word 之间会保留一个空格，like this。

    ## 两种输入卡片

    ### 文献卡片（Literature Note）

    - **短引文**直接抄，长的改成转述。
      - 页码一定要写，否则回头找不到。
        - 第三层用实心小方块。
        - 同一层再来一项，检查缩进是否对齐。
      - 一张卡片只记一个想法，多了就拆。
    - **出处**写成固定格式：作者、书名、页码。
    - **不要评价**：文献卡片是对原文的忠实记录。

    ### 临时卡片（Fleeting Note）

    1. 灵光一现先记进收件箱，24 小时内处理。
    2. 处理时问自己：它能不能和已有的卡片连起来？
    3. 能连就写成永久卡片，不能连就删掉——大部分临时笔记都应该删掉。

    ## 任务清单

    一个写作者的周计划：

    - [x] 重读第二章「永久笔记」
    - [x] 整理上周读书会的三条文献卡片
    - [ ] 给「卡片盒笔记法」写一张索引卡片
    - [ ] 把索引卡片和「渐进式写作」那张连起来
      - [ ] 查一下 Luhmann 的编号规则
      - [x] 确认编号规则不是重点，连接才是

    ## 十条原则

    这份清单从 10 开始编号，是 AI 对话导出时常见的写法：

    10. 写作不是从空白页开始的，而是从已有的卡片开始。
    11. 每天写多少张卡片不重要，重要的是它们能不能互相引用。
    12. 不要按主题分类，让结构自己长出来。
    13. 一张卡片写一个想法，标题就是结论。
    14. 用自己的话写，不要摘抄。
    15. 想不清楚就写成对话，问自己「所以呢？」。
    16. 索引卡片（Index Note）是入口，不是目录。
    17. 每周回看一次收件箱，清空它。
    18. 项目结束后，把项目卡片归档或删掉。
    19. 相信过程：卡片盒在三十张之前看不出价值。

    带右括号的编号，有些编辑器导出时会这样写：

    1) 准备一张 A6 纸，或者打开一个笔记软件。
    2) 读完一段，合上书。
    3) 用自己的话写下来，不超过五句话。
    4) 写上出处和日期。
    5) 放进卡片盒，并找到两三张可以连接的卡片。

    ## 紧凑与松散

    紧凑列表（项之间没有空行）适合并列的短句：

    - 标题
    - 正文
    - 出处
    - 日期

    松散列表（项之间有空行）适合每项都有几句话的场合：

    - **文献卡片**是对原文的忠实记录，重点是准确，不要掺进自己的评价。

    - **永久卡片**是三方对话的产物——你、原文、已有的卡片——重点是连接。

    - **临时卡片**只负责不让灵感溜走，24 小时内不处理就删掉。

    ## 一张卡片的解剖

    | 部分 | 内容 | 是否必填 |
    |:-----|:----:|---------:|
    | 标题 | 一句话结论，例如「*写作是思考的方式*」 | 必填 |
    | 正文 | 3–5 句完整的句子，可以带 `代码` | 必填 |
    | 出处 | 书名、作者、页码 | 必填 |
    | 连接 | 指向其他卡片的链接，比如 [十条原则](#十条原则) | 建议 |
    | 日期 | 2026-12-18 | 可选 |

    表格单元格里也可以有**粗体**、~~删除线~~、[外部链接](https://commonmark.org) 和行内 `code`。

    ## 引用与嵌套

    > 读书时划线很容易，难的是把划线变成自己的话。
    >
    > > 一张卡片写一个想法。
    > > 标题就是结论。
    >
    > - 划线是「我知道了」
    > - 写卡片是「我懂了」
    >
    > ```swift
    > // 引用里的代码块
    > let note = Card(title: "写作是思考的方式")
    > ```

    引用里的多级列表：

    > 1. 第一项
    >    1. 子项
    >       - 第三层
    > 2. 第二项

    ## 代码

    带语言标注：

    ```swift
    struct Card: Identifiable {
        let id = UUID()
        var title: String
        var body: String
        var links: [UUID] = []

        /// 用自己的话重写，不要摘抄
        func rewritten(in ownWords: String) -> Card {
            var copy = self
            copy.body = ownWords
            return copy
        }
    }
    ```

    不带语言标注：

    ```
    编号：20261218-ao3
    标题：写作不是从空白页开始
    连接：20261218-ao1, 20261130-km7
    ```

    一行很长的代码，用来检查横向滚动：

    ```
    let veryLongVariableName = "这是一段非常非常非常非常非常非常非常非常非常非常非常非常非常非常非常长的字符串，用来测试代码块的横向滚动。"
    ```

    ## 图片

    一张远程图片，比栏宽，应该缩到栏宽：

    ![读书会那天，趴在木地板上不肯走的小狗](https://picsum.photos/id/237/1200/800)

    一张很小的远程图片，按它本来的像素尺寸显示（96 点宽），不放大：

    ![一个很小的图](https://picsum.photos/id/237/96/96)

    同目录下的本地图片，这个文件在模拟器里不存在，应显示占位图：

    ![covers/smart-notes-cover.jpg](covers/smart-notes-cover.jpg)

    alt 像图注的本地图片，文件同样不存在：

    ![《卡片笔记写作法》封面，中文版 2021 年](covers/cover.jpg)

    图片也可以出现在段落中间：这是句子的前半句。![小图标](https://picsum.photos/id/237/96/96) 这是句子的后半句。

    ## 行内格式与行内 HTML

    这一段有 **粗体**、*斜体*、***粗斜体***、~~删除线~~、`行内代码`、[外部链接](https://commonmark.org) 和 [页内链接](#两种输入卡片)。
    行内 HTML 会去掉标签只留内容：<b>加粗标签</b> 变成普通文字，<em>强调标签</em> 也是，<br>标签则变成换行。
    裸网址 https://swift.org/migration/documentation/swift-6-concurrency-migration-guide/ 应该可以点开。
    脚注暂不支持，会原样显示：脚注[^1]。数学公式会排版：$E = mc^2$。

    [^1]: 这里是脚注的定义，解析器暂不处理脚注， 这一行应该作为普通文字显示出来。

    ## 行内公式在文字里的位置

    xxxxxxx $(x)$ xxxxxxx

    带上下标的 $x_i^2$、$a_{n+1}$，带分式的 $\\frac{a}{b}$，带求和的 $\\sum_{i=1}^{n} a_i$：公式的基线和文字的基线重合，上下才居中。

    ## 常见问题

    ### 怎么写出处

    作者、书名、页码，三样缺一不可。电子书没有页码就写章节。

    ### 要不要分类

    不要。分类是提前替未来的自己拿主意，卡片盒要的是连接。

    ## 重复标题

    ### 怎么写出处

    这是一个和上面同名的标题，锚点应该是「怎么写出处-1」。[跳到第二个](#怎么写出处-1)。
    [回到开头的标题](#卡片盒笔记法从读到写)。

    ---

    ## 原始 HTML 块

    <details>
    <summary>点开查看卡片模板</summary>
    标题 → 正文 → 出处 → 连接
    </details>

    ## 最后

    写作不是从空白页开始的，而是从已有的卡片开始。
    """ }()

    static let all = frontMatter + body

    /// 正文重复 30 遍，约 10 万字
    static let long = frontMatter + Array(repeating: body, count: 30).joined(separator: "---\n\n")
}
#endif
