import MarkReaderCore
import SwiftUI

/// 引用：左侧 3pt 强调色竖条，里面是完整的块，列表、代码、嵌套引用都可以有。
/// 其中的普通段落用次要色。
struct QuoteBlockView: View {
    let children: [MarkdownBlock]
    let style: ReaderStyle
    let depth: Int
    /// 这段引用自己的路径，子块的路径在它后面追加下标
    let path: [Int]
    /// 竖条里最上面的一行字：认不出类型的提示框把它的标题留在这里
    var title: String? = nil

    var body: some View {
        QuoteLayout(barWidth: 3, spacing: 12) {
            RoundedRectangle(cornerRadius: 2).fill(style.theme.accent)
            VStack(alignment: .leading, spacing: 0) {
                if let title {
                    Text(title)
                        .foregroundStyle(style.theme.secondary)
                        .padding(.bottom, style.blockSpacing)
                }
                ForEach(Array(children.enumerated()), id: \.offset) { index, child in
                    BlockView(block: child, style: style, depth: depth, path: path + [index],
                              paragraphColor: child.isParagraph ? style.theme.secondary : nil,
                              spaceAbove: style.space(above: child, after: index > 0 ? children[index - 1] : nil))
                        .id(BlockPath.id(path + [index]))
                }
            }
        }
    }
}

/// 引用的排版：竖条高度跟随整体，内容按剩余宽度排版；整体高度只由内容决定。
/// 不用 HStack + Shape：Shape 两个方向都能伸缩，引用套引用时外层会把它当成可伸缩的子视图，
/// 把高度在兄弟之间重新分配，段落会被截断。
struct QuoteLayout: Layout {
    let barWidth: CGFloat
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let content = subviews[1].sizeThatFits(contentProposal(proposal))
        return CGSize(width: content.width + barWidth + spacing, height: content.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.minY),
                          proposal: ProposedViewSize(width: barWidth, height: bounds.height))
        subviews[1].place(at: CGPoint(x: bounds.minX + barWidth + spacing, y: bounds.minY),
                          proposal: ProposedViewSize(width: max(0, bounds.width - barWidth - spacing),
                                                     height: bounds.height))
    }

    private func contentProposal(_ proposal: ProposedViewSize) -> ProposedViewSize {
        ProposedViewSize(width: proposal.width.map { max(0, $0 - barWidth - spacing) },
                         height: proposal.height)
    }
}

private extension MarkdownBlock {
    var isParagraph: Bool {
        if case .paragraph = self { return true }
        return false
    }
}
