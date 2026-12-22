import SwiftUI

/// 底部的进度百分比。单独成一个视图：它只依赖滚动协调里的位置和高度，
/// 滚动时重画的只有它，阅读页和屏幕上的正文不跟着重算。
struct ReaderProgressLabel: View {
    let scroll: ReaderScrollCoordinator

    var body: some View {
        Text("\(Int(ReaderProgress.fraction(offset: scroll.offset, contentHeight: scroll.contentHeight, viewportHeight: scroll.viewportHeight) * 100))%")
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
            // 界面测试拿它当「工具栏在不在」的信号（原来的字号滑杆 12-22 撤了，进度是底栏唯一住户）
            .accessibilityIdentifier("reader-progress")
    }
}
