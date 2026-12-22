import SwiftUI
import UIKit

extension View {
    /// 手指在这个滚动区里按下时报一次按在哪儿，给的是窗口坐标。挂在滚动区里的正文上。
    /// 点了链接弹出来的预览靠它贴着点的那一处放；按下就报，比链接自己的响应早。
    func onTouchDown(_ action: @escaping (CGPoint) -> Void) -> some View {
        background(TouchSpotReader(action: action))
    }
}

/// 手指最近一次按在正文里的哪儿、一共按了几次
@Observable
final class TouchTrail {
    /// 窗口坐标；还没按过是 nil
    private(set) var spot: CGPoint?
    /// 每按一下加一
    private(set) var count = 0

    func record(_ spot: CGPoint) {
        self.spot = spot
        count += 1
    }
}

private struct TouchSpotReader: UIViewRepresentable {
    let action: (CGPoint) -> Void

    func makeUIView(context: Context) -> SpotView { SpotView() }

    func updateUIView(_ view: SpotView, context: Context) {
        view.onDown = action
    }

    final class SpotView: UIView {
        var onDown: ((CGPoint) -> Void)?
        private var watcher: TouchDownRecognizer?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let watcher { watcher.view?.removeGestureRecognizer(watcher) }
            watcher = nil
            // 从里往外找，最外面那个滚动视图才是阅读页的（代码块、表格自己也有横向滚动的）
            var scroll: UIScrollView? = nil
            var ancestor = superview
            while let current = ancestor {
                if current is UIScrollView { scroll = current as? UIScrollView }
                ancestor = current.superview
            }
            guard window != nil, let scroll else { return }
            let watcher = TouchDownRecognizer()
            watcher.onDown = { [weak self] spot in self?.onDown?(spot) }
            scroll.addGestureRecognizer(watcher)
            self.watcher = watcher
        }
    }
}

/// 只记手指按下的位置：记完这次触摸就退出，不认手势。滚动、点按、链接都照常，不会被它拖住
private final class TouchDownRecognizer: UIGestureRecognizer {
    var onDown: ((CGPoint) -> Void)?

    init() {
        super.init(target: nil, action: nil)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        // 记完必须马上退出：停在「可能成立」里，系统会等它拿定主意才把手指抬起发给正文，点正文的手势就不响应了
        state = .failed
        guard let touch = touches.first, let window = view?.window else { return }
        onDown?(touch.location(in: window))
    }
}
