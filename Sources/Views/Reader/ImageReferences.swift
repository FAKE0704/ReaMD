import MarkReaderCore

/// 正文里的图片引用：`![](插图/a.png)` 和 `![[a.png]]` 都算，嵌在链接、引用、列表、提示框、表格里的也在内。
/// 阅读页用它知道有没有找不到的图片，好请读者选一次图片所在的文件夹。
enum ImageReferences {
    /// 按相对路径写的图片里，现在找不到文件的那些，按出现的次序，不重复。
    /// 找法和正文里画图片用的是同一个 `assets`：正文里显示成「找不到图片」的，这里才列出来
    static func missing(in parsed: ParsedDocument, assets: ReaderAssets) -> [String] {
        var seen: Set<String> = []
        var missing: [String] = []

        func note(_ source: String, found: ImageSource) {
            guard seen.insert(source).inserted else { return }
            if case .missing = found { missing.append(source) }
        }

        func visit(_ nodes: [InlineNode]) {
            for node in nodes {
                switch node {
                case .image(let source, _):
                    note(source, found: assets.image(source))
                case .embed(let target, _) where ReaderAssets.isImage(target: target):
                    note(target, found: assets.embeddedImage(target))
                case .emphasis(let children), .strong(let children), .strikethrough(let children),
                     .link(_, let children), .wikilink(_, let children):
                    visit(children)
                // 嵌入不是图片的（嵌的是笔记），上面带 `where` 的那一条不收，落到这儿什么都不做
                case .text, .lineBreak, .code, .embed, .math:
                    break
                }
            }
        }

        parsed.walk { block, _ in
            for inlines in block.inlineGroups { visit(inlines) }
        }
        return missing
    }
}

private extension MarkdownBlock {
    /// 这个块里直接写的行内内容。列表项、引用、提示框里装的是别的块，遍历会自己下去
    var inlineGroups: [[InlineNode]] {
        switch self {
        case .heading(_, _, let inlines), .paragraph(let inlines): return [inlines]
        case .table(let table): return table.head + table.body.flatMap { $0 }
        case .code, .divider, .html, .quote, .list, .callout: return []
        }
    }
}
