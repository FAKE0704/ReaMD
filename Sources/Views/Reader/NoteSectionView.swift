import MarkReaderCore
import SwiftUI

/// 一篇笔记的正文，可以只取某个标题下面那一段：读了、解析了再显示，读不出来给个占位。
/// 嵌入的笔记（`NoteEmbedView`）和点链接弹出来的预览（`NotePreviewCard`）都用它。
struct NoteSectionView: View {
    let link: VaultIndex.Link
    let style: ReaderStyle
    /// 最多显示几块；不给就整段都显示
    var limit: Int? = nil

    @State private var phase: Phase = .loading
    /// 给里面各块的路径用的记号。取负数，不会和正文里任何一块的路径撞上，滚动定位也就不会落进它里面。
    @State private var token = -Int.random(in: 1...1_000_000_000)

    private enum Phase {
        case loading
        case missing
        case loaded(ParsedDocument)
    }

    /// 里面的块从写这个链接的笔记出发找东西；嵌入链上多一篇
    private var innerStyle: ReaderStyle {
        var inner = style
        inner.assets = style.assets.nesting(link.note)
        return inner
    }

    var body: some View {
        Group {
            switch phase {
            case .loading:
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
            case .missing:
                AttachmentPlaceholder(icon: "doc.questionmark", title: String(localized: "读不出这篇笔记"), detail: link.note.name, style: style)
            case .loaded(let document):
                let blocks = Array(Self.section(of: document, from: link.heading).prefix(limit ?? Int.max))
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                        BlockView(block: block, style: innerStyle, path: [token],
                                  spaceAbove: style.space(above: block, after: index > 0 ? blocks[index - 1] : nil))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .task(id: link.note.path) { await load() }
    }

    private func load() async {
        guard let text = await style.assets.load(link.note) else {
            phase = .missing
            return
        }
        let document = await Task.detached(priority: .userInitiated) { ReaderParsing.parse(text) }.value
        guard !Task.isCancelled else { return }
        phase = .loaded(document)
    }

    /// `![[笔记#标题]]` 展开的范围：从那个标题起（连它一起），到下一个同级或更高级的标题之前；没写标题就是整篇。
    static func section(of document: ParsedDocument, from heading: String?) -> [MarkdownBlock] {
        guard let heading else { return document.blocks }
        func titled(_ block: MarkdownBlock, _ name: String) -> Bool {
            // 公式按原文比：和双链里写的一样
            if case .heading(_, _, let inlines) = block { return inlines.readableText.caseInsensitiveCompare(name) == .orderedSame }
            return false
        }
        func level(_ block: MarkdownBlock) -> Int? {
            if case .heading(let level, _, _) = block { return level }
            return nil
        }
        // `一级#二级` 这种写法按最后一级算
        let names = heading.split(separator: "#").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let start = document.blocks.firstIndex(where: { block in names.contains { titled(block, $0) } }),
              let startLevel = level(document.blocks[start]) else { return document.blocks }
        let end = document.blocks[(start + 1)...].firstIndex { block in
            level(block).map { $0 <= startLevel } ?? false
        } ?? document.blocks.count
        return Array(document.blocks[start..<end])
    }
}
