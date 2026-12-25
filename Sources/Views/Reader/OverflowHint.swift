import SwiftUI

/// 横向能滚的一块（代码块、表格）：右边还有内容时右缘一道渐隐提醒，滚到头就没了。
/// 滚动条是藏着的，表格第一列一长，读者不知道右边还有东西（12-23 前端评审）。
/// `tint` 是容器的底色：渐隐从透明到它，和底色接得上。
///
/// 容器多宽、内容多宽自己量（`onGeometryChange` 排完版就报），横向滚了多少问系统的滚动几何；
/// 不直接拿滚动几何算「右边还有没有」——它在静止时不一定回调，第一版就是这么不出提示的。
/// iOS 17 上没有这两个回调，不出提示。
struct OverflowingScroll<Content: View>: View {
    let tint: Color
    @ViewBuilder let content: () -> Content
    @State private var contentWidth: CGFloat = 0
    @State private var containerWidth: CGFloat = 0
    @State private var offsetX: CGFloat = 0

    private var moreToTheRight: Bool {
        contentWidth > 0 && offsetX + containerWidth < contentWidth - 1
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            content()
                .modifier(WidthReader { contentWidth = $0 })
        }
        .modifier(WidthReader { containerWidth = $0 })
        .modifier(OffsetReader { offsetX = $0 })
        .overlay(alignment: .trailing) {
            if moreToTheRight {
                LinearGradient(colors: [tint.opacity(0), tint], startPoint: .leading, endPoint: .trailing)
                    .frame(width: 28)
                    .allowsHitTesting(false)
                    .transition(.opacity)
                    .accessibilityLabel(String(localized: "右边还有内容，可以横向滚动"))
                    .accessibilityIdentifier("overflow-hint")
            }
        }
        .animation(.easeOut(duration: 0.2), value: moreToTheRight)
    }
}

/// 自己排出来多宽，变了就报（iOS 18 起）
private struct WidthReader: ViewModifier {
    let onChange: (CGFloat) -> Void

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onGeometryChange(for: CGFloat.self) { $0.size.width } action: { _, width in
                onChange(width)
            }
        } else {
            content
        }
    }
}

/// 横向滚了多少，滚了就报（iOS 18 起）
private struct OffsetReader: ViewModifier {
    let onChange: (CGFloat) -> Void

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.x } action: { _, x in
                onChange(x)
            }
        } else {
            content
        }
    }
}
