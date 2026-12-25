import Foundation

enum SampleDocument {
    /// 首次启动写进书库的示例文档：首启的示例就是产品演示。
    /// 中文那份的正文不要改：改了就得把 `LibraryStore.sampleVersion` 加一，已有的安装才会拿到新版。
    /// 英文是英文化（12-22）加的，按首选语言选一份；已有的中文安装不受影响。
    static let text = isEnglish ? english : zh

    /// 键即中文（开发语言 zh-Hans），英文回落到 en.lproj 的表
    private static let isEnglish = Bundle.main.preferredLocalizations.first == "en"

    private static let zh = """
    ---
    title: 欢迎使用 ReaMD
    ---

    一款**轻量、美观**的 Markdown 阅读器。右上角的 AA 按钮打开外观面板，主题、字体、字号都在那里调。

    ## 这份文档里有什么

    ### 列表

    - 列表可以嵌套
      - 第二层
        - 第三层
    - 也可以勾选
      - [x] 打开 ReaMD
      - [ ] 导入自己的文档

    ### 表格

    | 主题 | 适合 | 一句话 |
    |:-----|:----:|-------:|
    | 纸张 | 白天 | 像纸一样安静 |
    | 夜间 | 睡前 | 不刺眼 |
    | 护眼 | 长时间 | 看久了也舒服 |

    ### 公式

    行内的 $E = mc^2$ 嵌在文字中间，也有分数 $\\frac{a+b}{c-d}$、求和 $\\sum_{i=1}^{n} a_i$ 和带汉字的 $\\text{损失函数 } L(\\theta)$。

    $$
    \\begin{aligned}
    a &= b + c \\\\
    d &= e + f
    \\end{aligned}
    $$

    ### 代码

    ```swift
    func greet() -> String {
        "Hello, ReaMD!"
    }
    ```

    ### 引用

    > 简单，比复杂更难。

    ## 接着读

    长文可以打开大纲跳着读，也可以用[页内链接](#这份文档里有什么)回到上面。退出时记住位置，回来接着读。

    行内还有 ~~删除线~~、`行内代码` 和 [外部链接](https://swift.org)。

    ---

    回到书库，点右上角的「+」导入 `.md` 文件。祝你阅读愉快！
    """

    private static let english = """
    ---
    title: Welcome to ReaMD
    ---

    A **light, beautiful** Markdown reader. The AA button in the top-right opens the appearance panel — themes, fonts and text size all live there.

    ## What is inside

    ### Lists

    - Lists can nest
      - Second level
        - Third level
    - And take checkboxes
      - [x] Open ReaMD
      - [ ] Import your own notes

    ### Tables

    | Theme | Best for | In one line |
    |:------|:--------:|------------:|
    | Paper | Daytime | Quiet like paper |
    | Night | Bedtime | Easy on the eyes |
    | Green | Long sessions | Comfortable for hours |

    ### Math

    Inline $E = mc^2$ sits inside the text, along with fractions $\\frac{a+b}{c-d}$, sums $\\sum_{i=1}^{n} a_i$ and $\\text{loss } L(\\theta)$.

    $$
    \\begin{aligned}
    a &= b + c \\\\
    d &= e + f
    \\end{aligned}
    $$

    ### Code

    ```swift
    func greet() -> String {
        "Hello, ReaMD!"
    }
    ```

    ### Quotes

    > Simplicity is the ultimate sophistication.

    ## Keep reading

    For long documents, open the outline to jump around, or follow the [in-page link](#what is inside) back to the top. Your position is saved when you leave, so you pick up where you stopped.

    Inline text also comes in ~~strikethrough~~, `inline code` and [external links](https://swift.org).

    ---

    Back in the library, tap “+” in the top-right to import `.md` files. Happy reading!
    """
}
