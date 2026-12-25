import SwiftUI

/// 代码块和 HTML 块：等宽字体、圆角容器，横向可滚动；
/// 带语言标注时在右上角放一个小说明。
struct CodeBlockView: View {
    let code: String
    var language: String? = nil
    let color: Color
    let style: ReaderStyle

    private var showsLanguage: Bool { language.map { !$0.isEmpty } ?? false }

    /// 代码的文字。文内搜索时命中的地方衬上底色
    private var codeText: Text {
        guard let query = style.highlight else { return Text(code) }
        var text = AttributedString(code)
        InlineText.highlight(&text, query: query, accent: style.theme.accent)
        return Text(text)
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            // 右边还有代码时右缘渐隐一下（见 `OverflowingScroll`）
            OverflowingScroll(tint: style.theme.codeBackground) {
                codeText
                    .font(.system(size: style.codeSize, design: .monospaced))
                    .textSelection(.enabled)
            }
            .padding(14)
            .padding(.top, showsLanguage ? 14 : 0)
            if let language {
                Text(language)
                    .font(.caption2)
                    .foregroundStyle(style.theme.secondary)
                    .padding(.trailing, 14)
                    .padding(.top, 9)
            }
        }
        .foregroundStyle(color)
        .frame(maxWidth: .infinity, alignment: .leading)
        // 横向 ScrollView 两个方向都能伸缩，放进引用、列表的 VStack 里会被压扁或挤占邻居；
        // 高度按内容定死，只留横向伸缩
        .fixedSize(horizontal: false, vertical: true)
        .background(style.theme.codeBackground)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}
