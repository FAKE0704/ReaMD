import MarkReaderCore
import SwiftUI

/// 段落：只有文字就是一段 Text；带图片、嵌入时按原顺序竖排，
/// 文字一段一段、图片一张一张、嵌入的笔记一块一块。整段只有一张图的，就是一个图片块。
struct ParagraphView: View {
    let inlines: [InlineNode]
    let style: ReaderStyle
    /// 覆盖正文颜色（引用里的段落、勾选的任务项用次要色）
    var color: Color? = nil

    var body: some View {
        let runs = inlines.inlineRuns
        if runs.contains(where: \.isMedia) {
            VStack(alignment: .leading, spacing: style.lineSpacing) {
                ForEach(Array(runs.enumerated()), id: \.offset) { _, run in
                    switch run {
                    case .text(let nodes):
                        textView(nodes)
                    case .image(let source, let alt):
                        MarkdownImage(source: style.assets.image(source), alt: alt, style: style)
                    case .embed(let target, let argument):
                        embed(target, argument: argument)
                    case .math(let latex):
                        MathRenderer.block(latex, fontSize: style.fontSize, color: UIColor(color ?? style.theme.foreground))
                    }
                }
            }
        } else {
            textView(inlines)
        }
    }

    private func textView(_ nodes: [InlineNode]) -> some View {
        style.inline(nodes, mathColor: color)
            .lineSpacing(style.lineSpacing)
            .foregroundStyle(color ?? style.theme.foreground)
    }

    /// `![[…]]`：图片就地显示，笔记展开显示；找不到的、别的类型的文件给个占位
    @ViewBuilder private func embed(_ target: String, argument: String?) -> some View {
        let path = WikiTarget(target).path
        if ReaderAssets.isImage(target: target) {
            MarkdownImage(source: style.assets.embeddedImage(target), alt: (path as NSString).lastPathComponent,
                          style: style, limit: EmbedSize.parse(argument))
        } else if let link = style.assets.link(target) {
            if style.assets.embedded.count > 8 || style.assets.embedded.contains(link.note.path) {
                // 嵌入链上已经有它：再展开就转圈了，到这里为止
                AttachmentPlaceholder(icon: "arrow.triangle.2.circlepath", title: link.note.name,
                                      detail: String(localized: "循环嵌入，到这里不再展开"), style: style)
            } else {
                NoteEmbedView(link: link, style: style)
            }
        } else {
            AttachmentPlaceholder(icon: "questionmark.square.dashed", title: String(localized: "找不到"), detail: path, style: style)
        }
    }

}

private extension InlineRun {
    /// 图片、嵌入、独占一行的公式要单独占一块；文字排在一段里
    var isMedia: Bool {
        switch self {
        case .text: return false
        case .image, .embed, .math: return true
        }
    }
}
