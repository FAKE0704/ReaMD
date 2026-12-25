import ReaMDCore
import SwiftUI

/// 一个块级元素的视图。容器块（引用、提示框、列表）在这里递归下去，
/// 子块的 `id` 由父视图按路径加上，供 ScrollViewReader 定位。
struct BlockView: View {
    let block: MarkdownBlock
    let style: ReaderStyle
    /// 所在列表的嵌套深度，决定无序列表的符号
    var depth = 0
    /// 块在文档里的路径；只有容器块用它给子块拼路径
    var path: [Int] = []
    /// 段落颜色覆盖：引用里的段落、勾选的任务项用次要色
    var paragraphColor: Color? = nil
    /// 这一块上面留的空，由外面的容器按排版规则算好传进来（见 `ReaderStyle.space(above:after:)`）
    var spaceAbove: CGFloat = 0

    var body: some View {
        content
            .padding(.top, spaceAbove)
            .readerFrame(BlockPath.id(path), in: style.layout)
    }

    @ViewBuilder private var content: some View {
        // 下面用的都是带上这一块路径的那一份（见 `ReaderStyle.linkScope`）
        let style = style.inBlock(path)
        switch block {
        case .heading(let level, _, let inlines):
            HeadingView(level: level, inlines: inlines, style: style)
        case .paragraph(let inlines):
            ParagraphView(inlines: inlines, style: style, color: paragraphColor)
        case .code(let language, let code):
            CodeBlockView(code: code, language: language, color: style.theme.foreground, style: style)
        case .quote(let children):
            QuoteBlockView(children: children, style: style, depth: depth, path: path)
        case .callout(let callout):
            if let look = CalloutStyle.look(for: callout.type) {
                CalloutView(callout: callout, look: look, style: style, depth: depth, path: path)
            } else {
                // 认不出的类型按普通引用显示，标题文字留在最前面
                QuoteBlockView(children: callout.children, style: style, depth: depth, path: path, title: callout.title)
            }
        case .list(let kind, let tight, let items):
            ListBlockView(kind: kind, tight: tight, items: items, style: style, depth: depth, path: path)
        case .table(let table):
            TableBlockView(table: table, style: style)
        case .divider:
            Divider().padding(.vertical, 4)
        case .html(let html):
            CodeBlockView(code: html, color: style.theme.secondary, style: style)
        }
    }
}

extension MarkdownBlock {
    /// 是不是列表（列表套列表时深度要加一）
    var isList: Bool {
        if case .list = self { return true }
        return false
    }
}

/// 标题：字号按级别缩放，字重按级别分三档（见 `ReaderStyle.headingWeight`），多行的行距比正文紧，
/// 字体跟正文同一族（12-22 用户定的：换字体连标题一起换）。上方的留白由外面的容器给。
private struct HeadingView: View {
    let level: Int
    let inlines: [InlineNode]
    let style: ReaderStyle

    private var size: CGFloat { style.headingSize(level) }

    var body: some View {
        // 字体（含中文那一族）在 inline 里已按「中文/其它」逐段配好；这里再挂一个视图级的 .font()
        // 反而把西文那族盖到整条标题上（12-22 之前就是这么把中文盖掉的），所以不再设字体
        style.inline(inlines, fontSize: size, weight: style.headingWeight(level))
            .lineSpacing(style.headingLineSpacing(level))
            .foregroundStyle(style.theme.foreground)
    }
}
