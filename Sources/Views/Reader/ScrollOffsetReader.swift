import SwiftUI

extension View {
    /// 滚动区每滚一下就报一次「正文滚过顶部多少」，停在最上面时是 0。挂在滚动区上；
    /// 滚动区里的正文要加 `scrollOffsetAnchor()`，坐标空间要命名成 `scroll`。
    func onScrollOffsetChange(_ action: @escaping (CGFloat) -> Void) -> some View {
        modifier(ScrollOffsetReader(action: action))
    }

    /// 滚动区自己有多高（能看见的那一块），变了就报一次
    func onScrollViewportChange(_ action: @escaping (CGFloat) -> Void) -> some View {
        modifier(ScrollViewportReader(action: action))
    }

    /// 滚动停下来、或者手指开始拖动时各报一次。iOS 18 起才有；更早的系统上不报。
    func onScrollSettledChange(_ action: @escaping (ReaderScrollPhase) -> Void) -> some View {
        modifier(ScrollPhaseReader(action: action))
    }

    /// 滚动位置的参照点，加在滚动区里的正文上。
    func scrollOffsetAnchor() -> some View {
        modifier(ScrollOffsetAnchor())
    }
}

private struct ScrollOffsetReader: ViewModifier {
    let action: (CGFloat) -> Void

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top
            } action: { _, offset in
                action(offset)
            }
        } else {
            content.onPreferenceChange(OffsetKey.self) { action($0) }
        }
    }
}

private struct ScrollOffsetAnchor: ViewModifier {
    func body(content: Content) -> some View {
        // iOS 18 起位置由系统直接报，正文里不用放任何东西
        if #available(iOS 18.0, *) {
            content
        } else {
            content.background {
                GeometryReader { g in
                    Color.clear.preference(key: OffsetKey.self, value: -g.frame(in: .named("scroll")).minY)
                }
            }
        }
    }
}

private struct ScrollViewportReader: ViewModifier {
    let action: (CGFloat) -> Void

    func body(content: Content) -> some View {
        content.background {
            GeometryReader { g in
                Color.clear.onChange(of: g.size.height, initial: true) { _, height in action(height) }
            }
        }
    }
}

private struct ScrollPhaseReader: ViewModifier {
    let action: (ReaderScrollPhase) -> Void

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollPhaseChange { _, phase in
                switch phase {
                case .idle: action(.idle)
                case .interacting: action(.dragging)
                default: action(.moving)
                }
            }
        } else {
            content
        }
    }
}

/// 滚动的几种状态
enum ReaderScrollPhase {
    /// 停下来了
    case idle
    /// 手指拖着正文
    case dragging
    /// 惯性滑动、动画
    case moving
}

private struct OffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}
