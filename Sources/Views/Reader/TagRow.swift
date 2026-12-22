import SwiftUI

/// 信息头里的 tags：一行行排开的标签胶囊。点开看同标签的笔记是以后的事，现在只是标出来。
struct TagRow: View {
    let tags: [String]
    let style: ReaderStyle

    var body: some View {
        FlowLayout {
            ForEach(Array(tags.enumerated()), id: \.offset) { _, tag in
                Text("#\(tag)")
                    .font(.caption)
                    .foregroundStyle(style.theme.secondary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(style.theme.secondary.opacity(0.12)))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "标签：\(tags.joined(separator: "、"))"))
        .accessibilityIdentifier("tags")
    }
}

/// 流式排布：一行放不下就换到下一行，靠左对齐。
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = place(in: CGRect(x: 0, y: 0, width: proposal.width ?? .greatestFiniteMagnitude, height: 0), subviews)
        return rows.size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        place(in: bounds, subviews).apply()
    }

    /// 先算每一项落在哪，返回怎么放和总共多大
    private func place(in bounds: CGRect, _ subviews: Subviews) -> (size: CGSize, apply: () -> Void) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        var origins: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, lineHeight: CGFloat = 0, width: CGFloat = 0
        for (index, size) in sizes.enumerated() {
            // 这一行放不下了，换行
            if index > 0, x + spacing + size.width > bounds.width {
                x = 0
                y += lineHeight + lineSpacing
                lineHeight = 0
            }
            if x > 0 { x += spacing }
            origins.append(CGPoint(x: x, y: y))
            x += size.width
            lineHeight = max(lineHeight, size.height)
            width = max(width, x)
        }
        return (CGSize(width: width, height: y + lineHeight), {
            for (index, subview) in subviews.enumerated() {
                subview.place(at: CGPoint(x: bounds.minX + origins[index].x, y: bounds.minY + origins[index].y),
                              proposal: ProposedViewSize(sizes[index]))
            }
        })
    }
}
