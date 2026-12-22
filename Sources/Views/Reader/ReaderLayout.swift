import MarkReaderCore
import SwiftUI

/// 阅读页里各块的位置：每块在正文坐标里占的那一块。正文坐标的原点就是滚动距离为 0 的地方，
/// 所以一块的 `minY` 等于滚动距离时，它的顶边正好贴着屏幕的可视顶边。
///
/// 只记量过的块，也就是屏幕上和附近的，别的不猜。位置在正文坐标里不随滚动变，量一次管到版面再变为止。
/// 更新很频繁，所以不是可观察对象：要用的时候直接读，不让视图跟着重算。
@MainActor
final class ReaderLayout {
    // 量位置的闭包是并发执行的，读不了主线程隔离的属性，所以这一条不隔离
    nonisolated static let contentSpace = "reader-content"

    var frames: [String: CGRect] = [:]

    /// 可视顶边落在哪一块上，按 `anchors` 认出来是哪一块。嵌套的块（列表项里的段落、引用里的块）比包着它的容器更具体，
    /// 取里面那一块。嵌入的笔记里的块不在锚点表里，不算。
    func block(atTop offset: CGFloat, in anchors: AnchorTable) -> (path: [Int], anchor: ReadingPosition.Anchor, frame: CGRect)? {
        var best: (path: [Int], anchor: ReadingPosition.Anchor, frame: CGRect)?
        for (id, frame) in frames {
            // 顶边落在这一块里；半点的余量是给行间的细缝留的
            guard frame.minY <= offset + 0.5, frame.maxY > offset + 0.5,
                  let path = BlockPath.path(from: id), let anchor = anchors.anchor(for: path) else { continue }
            if best.map({ frame.minY > $0.frame.minY }) ?? true { best = (path, anchor, frame) }
        }
        return best
    }
}

extension View {
    /// 把自己在阅读页正文坐标里的位置报给 `layout`。记阅读位置、算当前章节都靠它。
    func readerFrame(_ id: String, in layout: ReaderLayout?) -> some View {
        modifier(ReaderFrame(id: id, layout: layout))
    }
}

private struct ReaderFrame: ViewModifier {
    let id: String
    let layout: ReaderLayout?

    func body(content: Content) -> some View {
        if let layout {
            if #available(iOS 18.0, *) {
                content.onGeometryChange(for: CGRect.self) { $0.frame(in: .named(ReaderLayout.contentSpace)) } action: { _, frame in
                    layout.frames[id] = frame
                }
            } else {
                content.background {
                    GeometryReader { g in
                        Color.clear.preference(key: FrameKey.self, value: Frame(rect: g.frame(in: .named(ReaderLayout.contentSpace))))
                    }
                }
                .onPreferenceChange(FrameKey.self) { layout.frames[id] = $0.rect }
            }
        } else {
            content
        }
    }
}

/// 偏好值的类型要能比较；`CGRect` 自己不能
private struct Frame: Equatable {
    let rect: CGRect
}

private struct FrameKey: PreferenceKey {
    static var defaultValue = Frame(rect: .zero)
    static func reduce(value: inout Frame, nextValue: () -> Frame) { value = nextValue() }
}
