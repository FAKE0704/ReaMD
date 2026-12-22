import MarkReaderCore
import SwiftUI

/// 嵌入的笔记 `![[另一篇笔记]]`：在正文里展开显示那篇笔记的内容，顶上标着来源名。
/// `![[笔记#标题]]` 只展开那个标题下面的内容。读不出来时给个占位。
struct NoteEmbedView: View {
    let link: VaultIndex.Link
    let style: ReaderStyle

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Label {
                Text(link.note.name)
            } icon: {
                Image(systemName: "doc.on.doc")
            }
            .font(.system(size: style.smallSize))
            .foregroundStyle(style.theme.secondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            Divider()
            NoteSectionView(link: link, style: style)
                .padding(12)
        }
        .background(style.theme.codeBackground.opacity(0.45))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("note-embed \(link.note.path)")
    }
}
