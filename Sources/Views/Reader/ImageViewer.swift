import SwiftUI

/// 阅读页里点一下图片，用它全屏查看。由阅读页提供；别处是 `nil`。
struct ShowImageAction {
    let show: @MainActor (ImageViewer.Source) -> Void

    @MainActor func callAsFunction(_ source: ImageViewer.Source) { show(source) }
}

private struct ShowImageKey: EnvironmentKey {
    static let defaultValue: ShowImageAction? = nil
}

extension EnvironmentValues {
    var showImage: ShowImageAction? {
        get { self[ShowImageKey.self] }
        set { self[ShowImageKey.self] = newValue }
    }
}

/// 全屏看图：双指缩放、放大后可以拖动；双击在原大和 2.5 倍之间切换；
/// 点一下、按右上角的叉、或者往下甩，都能关掉。
struct ImageViewer: View {
    /// 一次展示。每次点开都是新的一次，同一张图连点两次也弹得出来。
    struct Presentation: Identifiable {
        let id = UUID()
        let source: Source
    }

    enum Source {
        /// 已经解码好的本地图
        case uiImage(UIImage)
        /// 远程图下载好后 SwiftUI 给的图
        case image(Image)

        @ViewBuilder fileprivate var view: some View {
            switch self {
            case .uiImage(let image): Image(uiImage: image).resizable()
            case .image(let image): image.resizable()
            }
        }
    }

    let source: Source
    @Environment(\.dismiss) private var dismiss
    @State private var scale: CGFloat = 1
    @GestureState private var pinch: CGFloat = 1
    @State private var offset: CGSize = .zero
    @GestureState private var drag: CGSize = .zero
    /// 关闭只放行一次
    @State private var closing = false

    private var shownScale: CGFloat { scale * pinch }
    private var shownOffset: CGSize {
        CGSize(width: offset.width + drag.width, height: offset.height + drag.height)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            GeometryReader { g in
                let canvas = g.size
                source.view
                    .scaledToFit()
                    .scaleEffect(shownScale)
                    .offset(shownOffset)
                    .frame(width: canvas.width, height: canvas.height)
                    .gesture(
                        MagnificationGesture()
                            .updating($pinch) { value, state, _ in state = value }
                            .onEnded { value in scale = min(5, max(1, scale * value)) }
                            .simultaneously(with: dragGesture(in: canvas))
                    )
                    .onTapGesture(count: 2) {
                        withAnimation(.spring(duration: 0.3)) {
                            // 放大着就回到原大，原大就放大
                            let zoomed = scale > 1
                            scale = zoomed ? 1 : 2.5
                            offset = .zero
                        }
                    }
                    .accessibilityIdentifier("full-screen-image")
            }
            Button {
                close()
            } label: {
                Image(systemName: "xmark")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .padding(10)
                    .background(.white.opacity(0.18), in: Circle())
            }
            .accessibilityLabel(String(localized: "关闭"))
            .accessibilityIdentifier("close-image")
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .padding(.trailing, 16)
            .padding(.top, 8)
        }
        .contentShape(Rectangle())
        // 点空白处关掉。图自己不响应单击，点在图上只会被当成准备拖动
        .onTapGesture {
            close()
        }
        .statusBarHidden()
    }

    /// 关闭只放行一次。叉的 Button 和整页的单击是两条并行通路，同一根手指的点偶尔两条都派发；
    /// dismiss 进两次拆除事务，SwiftUI 会把第二次的渲染做进死路（12-22 采样抓到：单事务里
    /// 深层 ForEach 反复 applyNodes 不返回，主线程挂死到看门狗杀进程，界面测试 12-21 起时好时坏就是它）
    private func close() {
        guard !closing else { return }
        closing = true
        dismiss()
    }

    private func dragGesture(in canvas: CGSize) -> some Gesture {
        DragGesture(minimumDistance: shownScale > 1 ? 0 : 12)
            .updating($drag) { value, state, _ in state = value.translation }
            .onEnded { value in
                // 没放大时往下甩：关掉
                guard scale > 1 else {
                    if value.translation.height > 120 { close() }
                    return
                }
                offset = clamped(CGSize(width: offset.width + value.translation.width, height: offset.height + value.translation.height),
                                 in: canvas)
            }
    }

    /// 放大后拖动有边：不让图整个拖出屏幕
    private func clamped(_ value: CGSize, in canvas: CGSize) -> CGSize {
        let margin: CGFloat = 60
        let limitX = canvas.width * (scale - 1) / 2 + margin
        let limitY = canvas.height * (scale - 1) / 2 + margin
        return CGSize(width: min(limitX, max(-limitX, value.width)), height: min(limitY, max(-limitY, value.height)))
    }
}
