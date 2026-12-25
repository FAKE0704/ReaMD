import SwiftUI

/// 右下角的进度胶囊：百分比加一道 2 点细的进度线，主题色。底栏 12-23 撤了（只剩这一条被动信息，不值得占一整条工具栏）。
/// 单独成一个视图：它只依赖滚动协调里的位置和高度，滚动时重画的只有它，阅读页和屏幕上的正文不跟着重算。
/// 不响应点击（见 `ReaderView`）：点到它底下的正文照样是切换沉浸阅读。
struct ReaderProgressChip: View {
    let scroll: ReaderScrollCoordinator
    let theme: ReadingTheme

    var body: some View {
        let fraction = ReaderProgress.fraction(offset: scroll.offset, contentHeight: scroll.contentHeight,
                                               viewportHeight: scroll.viewportHeight)
        VStack(spacing: 3) {
            Text("\(Int(fraction * 100))%")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(theme.secondary)
                // 界面测试拿它当「工具栏在不在」的信号（VaultUITests 沉浸阅读那几条）
                .accessibilityIdentifier("reader-progress")
            ProgressLine(fraction: fraction, color: theme.accent, track: theme.secondary)
                .frame(width: 30, height: 2)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(theme.codeBackground, in: Capsule())
        .overlay(Capsule().strokeBorder(theme.secondary.opacity(0.15)))
    }
}

/// 一道细线，读过的部分是强调色
private struct ProgressLine: View {
    let fraction: CGFloat
    let color: Color
    let track: Color

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(track.opacity(0.25))
                Capsule().fill(color).frame(width: max(2, g.size.width * fraction))
            }
        }
    }
}
