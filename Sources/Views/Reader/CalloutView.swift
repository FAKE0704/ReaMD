import ReaMDCore
import SwiftUI

/// 提示框：带颜色的圆角块，顶上一行图标和标题，下面是框里的内容。
/// 类型后面带 `-` 或 `+` 的可以点标题那一行折叠、展开：带 `-` 的一开始是收起的。
struct CalloutView: View {
    let callout: MarkdownCallout
    let look: CalloutStyle.Look
    let style: ReaderStyle
    let depth: Int
    /// 这一段提示框自己的路径，子块的路径在它后面追加下标
    let path: [Int]

    @State private var expanded: Bool

    init(callout: MarkdownCallout, look: CalloutStyle.Look, style: ReaderStyle, depth: Int, path: [Int]) {
        self.callout = callout
        self.look = look
        self.style = style
        self.depth = depth
        self.path = path
        _expanded = State(initialValue: callout.folding != .collapsed)
    }

    /// 类型后面带了 `-` 或 `+` 才能折叠
    private var isFoldable: Bool { callout.folding != .fixed }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if expanded {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(callout.children.enumerated()), id: \.offset) { index, child in
                        BlockView(block: child, style: style, depth: depth, path: path + [index],
                                  spaceAbove: style.space(above: child, after: index > 0 ? callout.children[index - 1] : nil))
                            .id(BlockPath.id(path + [index]))
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 12)
            }
        }
        .background(look.color.opacity(0.08))
        .background(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2).fill(look.color).frame(width: 4)
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("callout \(callout.type)")
    }

    /// 能折叠的，标题那一行是个按钮；不能折叠的就是一行普通的标题
    @ViewBuilder private var header: some View {
        if isFoldable {
            Button {
                withAnimation(.default) { expanded.toggle() }
            } label: {
                headerLabel
            }
            .buttonStyle(.plain)
        } else {
            headerLabel
        }
    }

    /// 标题用正文的颜色：类型的颜色直接写在浅色的底上太淡，只留给图标和左侧的竖条
    private var headerLabel: some View {
        HStack(spacing: 8) {
            Image(systemName: look.icon)
                .foregroundStyle(look.color)
            // 标题可能是中文（或混着中文）：按「中文/其它」分段配字体，中文跟正文那族（12-22 修）
            Text(style.fontSet.attributed(callout.title ?? look.title, size: style.fontSize, weight: .semibold))
                .foregroundStyle(Color.primary)
            Spacer()
            if isFoldable {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.secondary)
                    .rotationEffect(.degrees(expanded ? 90 : 0))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}
