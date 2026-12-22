import MarkReaderCore
import SwiftUI

/// 列表：符号按嵌套深度轮换；项的第一段排在符号右边，
/// 其余块（子列表、代码块……）在下面缩进排开。
struct ListBlockView: View {
    let kind: ListKind
    let tight: Bool
    let items: [ListItem]
    let style: ReaderStyle
    let depth: Int
    /// 这个列表自己的路径，项里的块在它后面追加「项下标、块下标」
    let path: [Int]

    private static let bullets = ["circle.fill", "circle", "square.fill"]

    private var itemSpacing: CGFloat { tight ? style.tightSpacing : style.looseSpacing }

    var body: some View {
        VStack(alignment: .leading, spacing: itemSpacing) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                ListItemView(item: item, marker: Self.marker(kind: kind, index: index, depth: depth),
                             style: style, depth: depth, path: path + [index], itemSpacing: itemSpacing)
            }
        }
    }

    /// 列表项前面的记号：无序用 SF Symbol（• ◦ ▪ 的形状，着色和大小都可控），有序用编号
    enum Marker {
        case symbol(String)
        case number(String)
    }

    /// 无序列表按深度轮换 • ◦ ▪；有序列表第一层是「起始编号 + 序号」，往下两层换成 a. 和 i.，再往下轮回来。
    static func marker(kind: ListKind, index: Int, depth: Int) -> Marker {
        switch kind {
        case .unordered:
            return .symbol(bullets[((depth % bullets.count) + bullets.count) % bullets.count])
        case .ordered(let start, let delimiter):
            return .number(ListLabels.ordered(start + index, depth: depth, delimiter: delimiter))
        }
    }
}

/// 一个列表项：符号列 + 内容列。任务项的符号是方框，勾选后文字用次要色。
private struct ListItemView: View {
    let item: ListItem
    let marker: ListBlockView.Marker
    let style: ReaderStyle
    let depth: Int
    /// 项的路径，里面每块再追加自己的下标
    let path: [Int]
    let itemSpacing: CGFloat

    private let markerSpacing: CGFloat = 6

    private var contentColor: Color? {
        item.checkbox == true ? style.theme.secondary : nil
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: markerSpacing) {
            markerView
                .foregroundStyle(style.theme.accent)
                .frame(minWidth: style.listIndent, alignment: .trailing)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(item.blocks.enumerated()), id: \.offset) { index, block in
                    BlockView(block: block, style: style, depth: block.isList ? depth + 1 : depth,
                              path: path + [index], paragraphColor: contentColor,
                              spaceAbove: space(above: block, at: index))
                        .id(BlockPath.id(path + [index]))
                }
            }
        }
    }

    /// 项里一块上面的空：第一块不留；子列表上面只留一点；其余按列表的疏密。
    /// 标题前多留、紧跟标题的留得少，这两条和正文里一样。
    private func space(above block: MarkdownBlock, at index: Int) -> CGFloat {
        guard index > 0 else { return 0 }
        if block.isList { return style.nestedListSpacing }
        if let level = block.headingLevel { return itemSpacing + style.headingSpace(level) }
        return item.blocks[index - 1].isHeading ? style.afterHeadingSpacing : itemSpacing
    }

    @ViewBuilder
    private var markerView: some View {
        if let checked = item.checkbox {
            Image(systemName: checked ? "checkmark.square.fill" : "square")
                .font(.system(size: style.smallSize))
        } else {
            switch marker {
            case .symbol(let name):
                // 小圆点：底边抬到基线上方一点，和汉字的视觉中心对齐
                Image(systemName: name)
                    .font(.system(size: style.fontSize * 0.42))
                    .alignmentGuide(.firstTextBaseline) { d in d[.bottom] - style.fontSize * 0.12 }
            case .number(let text):
                Text(text)
                    .font(.system(size: style.fontSize))
            }
        }
    }
}
