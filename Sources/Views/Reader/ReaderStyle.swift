import ReaMDCore
import SwiftUI

/// 阅读页的排版参数：主题 + 字号，以及由字号推导出来的各级字号和间距。
/// 各个块视图只拿这一个值，不再分别传 theme 和 fontSize。
struct ReaderStyle {
    let fontSize: CGFloat
    let theme: ReadingTheme
    /// 正文（和标题，标题跟正文同一族）用的字体
    var fontSet = ReaderFontSet.system
    /// 从库里找笔记、附件的办法；不在库里读的文档一样都没有
    var assets = ReaderAssets()
    /// 各块在阅读页里的位置，由阅读页持有；没有就不量
    var layout: ReaderLayout? = nil
    /// 文内搜索的词：正文里命中的地方衬上底色。不在搜索时是 nil
    var highlight: String? = nil
    /// 这几段文字在哪一块里（`BlockView.path` 连成的串）。库里的笔记链接的地址里带上它（见 `InlineText.wikiURL`）：
    /// 同一篇里指向同一篇笔记的链接可以有好几个，预览靠它分清再点的是不是刚才那个（见 `ReaderView.follow`）
    var linkScope: String? = nil

    /// 系统文字大小每一档相对标准大小的倍数。滑杆的值是标准大小下的字号，系统调大调小，正文跟着走。
    static func scale(for size: DynamicTypeSize) -> CGFloat {
        switch size {
        case .xSmall: return 14.0 / 17
        case .small: return 15.0 / 17
        case .medium: return 16.0 / 17
        case .large: return 1
        case .xLarge: return 18.0 / 17
        case .xxLarge: return 20.0 / 17
        case .xxxLarge: return 22.0 / 17
        case .accessibility1: return 23.0 / 17
        case .accessibility2: return 28.0 / 17
        case .accessibility3: return 33.0 / 17
        case .accessibility4: return 40.0 / 17
        case .accessibility5: return 47.0 / 17
        @unknown default: return 1
        }
    }

    /// 正文行距
    var lineSpacing: CGFloat { fontSize * 0.45 }
    /// 多行标题的行距：比正文紧得多，两行标题才像一个标题（原来没设，走系统默认；12-23 前端评审）
    func headingLineSpacing(_ level: Int) -> CGFloat { headingSize(level) * 0.18 }
    /// 顶层块之间、引用和提示框里子块之间的距离
    var blockSpacing: CGFloat { fontSize * 0.8 }
    /// 紧跟在标题后面的那一块离标题多近：比块间距小，标题才和它管的内容贴在一起
    var afterHeadingSpacing: CGFloat { fontSize * 0.3 }
    /// 列表每深一层的缩进
    var listIndent: CGFloat { fontSize * 1.1 }
    /// 紧凑列表项之间的距离
    var tightSpacing: CGFloat { fontSize * 0.12 }
    /// 松散列表项之间的距离
    var looseSpacing: CGFloat { fontSize * 0.45 }
    /// 嵌套列表上方留的空
    var nestedListSpacing: CGFloat { fontSize * 0.15 }
    /// 表格、任务框等辅助文字比正文小一号
    var smallSize: CGFloat { fontSize - 1 }
    /// 代码块字号
    var codeSize: CGFloat { fontSize - 2 }

    /// 各级标题的字号
    func headingSize(_ level: Int) -> CGFloat {
        let ratios: [CGFloat] = [1.8, 1.5, 1.3, 1.15, 1, 1]
        return fontSize * ratios[min(max(level, 1), ratios.count) - 1]
    }

    /// 各级标题的字重：一二级 Bold、三四级 Semibold、五六级 Medium（12-23 前端评审：五六级和正文同字号，光靠字号分不开）。
    /// 注意随包的中文字体只有 Regular、Bold 两个字重，Semibold/Medium 会被 CoreText 吸附到其中一端——
    /// 所以五六级同时靠 `headingSpace` 的间距区分，不能只靠字重
    func headingWeight(_ level: Int) -> Font.Weight {
        switch min(max(level, 1), 6) {
        case 1, 2: return .bold
        case 3, 4: return .semibold
        default: return .medium
        }
    }

    /// 标题上方额外留的空，级别越低越少：标题前比标题后宽松。五六级那一档再紧一点，和正文贴得更近、像小标题
    func headingSpace(_ level: Int) -> CGFloat {
        let ratios: [CGFloat] = [1.3, 0.95, 0.7, 0.55]
        return fontSize * ratios[min(max(level, 1), ratios.count) - 1]
    }

    /// 一块上面要留多少空。容器里的第一块不留；标题前多留一些；紧跟在标题后面的那一块留得少一些。
    func space(above block: MarkdownBlock, after previous: MarkdownBlock?) -> CGFloat {
        guard let previous else { return 0 }
        if let level = block.headingLevel { return blockSpacing + headingSpace(level) }
        return previous.isHeading ? afterHeadingSpacing : blockSpacing
    }

    /// 行内节点 → `Text`，行内公式是嵌在里面的图。`fontSize` 不传就用正文字号（标题另有指定）。
    /// 搜索时命中的地方衬上底色（见 `highlight`）。
    /// - Parameter mathColor: 行内公式的颜色；不传用正文色。引用里、勾选的任务项里文字是次要色，公式要跟着换。
    func inline(_ nodes: [InlineNode], fontSize: CGFloat? = nil,
                weight: Font.Weight = .regular, mathColor: Color? = nil) -> Text {
        let images = InlineText.MathImageList()
        let attributed = InlineText.attributed(nodes, fontSize: fontSize ?? self.fontSize,
                                               weight: weight, fonts: fontSet, accent: theme.accent,
                                               secondary: theme.secondary, wikilinks: assets.link,
                                               markdownLinks: assets.markdownLink, highlight: highlight, linkScope: linkScope,
                                               mathColor: mathColor ?? theme.foreground, images: images)
        return InlineText.text(attributed, images: images.items)
    }

    /// 给一块里的文字用的那一份：链接的地址里带上这一块的路径
    func inBlock(_ path: [Int]) -> ReaderStyle {
        scopingLinks(to: path.map(String.init).joined(separator: "."))
    }

    /// 给表格里一格用的那一份：表格是一块、一格一格地排文字，块的路径后面再带上行、列，不同格子里的链接才不会认成同一个
    func inCell(row: Int, column: Int) -> ReaderStyle {
        scopingLinks(to: "\(linkScope ?? "").\(row).\(column)")
    }

    private func scopingLinks(to scope: String) -> ReaderStyle {
        var scoped = self
        scoped.linkScope = scope
        return scoped
    }
}

extension MarkdownBlock {
    /// 是不是标题
    var isHeading: Bool { headingLevel != nil }

    /// 标题的级别；不是标题是 nil
    var headingLevel: Int? {
        if case .heading(let level, _, _) = self { return level }
        return nil
    }
}
