import Foundation

/// 开头的信息头（`---` 包起来的 YAML）。
public struct DocumentMetadata: Hashable, Sendable {
    /// 信息头里的 `title`，没有就是 `nil`。
    public let title: String?
    /// 信息头里 `tags` 的每一项：去掉了首尾空白和引号、开头的 `#`；没有就是空数组
    public let tags: [String]
    /// 信息头里 `aliases` 的每一项；没有就是空数组
    public let aliases: [String]
    /// 信息头原文。
    public let frontMatter: String?

    public init(title: String?, tags: [String] = [], aliases: [String] = [], frontMatter: String?) {
        self.title = title
        self.tags = tags
        self.aliases = aliases
        self.frontMatter = frontMatter
    }

    public static let empty = DocumentMetadata(title: nil, frontMatter: nil)

    /// 只读开头的信息头，不解析正文。给「把库里每篇笔记的别名都看一眼」这类场合用。
    public static func read(from source: String) -> DocumentMetadata {
        FrontMatter.metadata(FrontMatter.split(SourceText.normalize(source)).raw)
    }
}

/// 大纲里的一项，对应一个标题。
public struct OutlineEntry: Hashable, Sendable, Identifiable {
    /// 页内锚点，和 `MarkdownBlock.heading` 的 `id` 一致。
    public let id: String
    public let level: Int
    public let text: String
    public let path: [Int]

    public init(id: String, level: Int, text: String, path: [Int]) {
        self.id = id
        self.level = level
        self.text = text
        self.path = path
    }
}

/// 可定位的一段文本，只算叶子块：段落、标题、代码块、表格、HTML 块，含嵌套在列表、引用和提示框里的。
/// 列表、引用和提示框是容器，本身不算，里面的内容各自算。
public struct TextUnit: Hashable, Sendable, Identifiable {
    public let path: [Int]
    public let text: String

    public init(path: [Int], text: String) {
        self.path = path
        self.text = text
    }

    public var id: String { BlockPath.id(path) }
}

/// 块在文档里的路径：从根一路数下来的子序号，比如 `[2]` 是第 3 个顶层块，`[2, 0, 1]` 是它第 1 个列表项里的第 2 块。
///
/// 列表多一层：路径先数到列表项，再数到项里的块。引用和提示框直接数到里面的块。
public enum BlockPath {
    public static func id(_ path: [Int]) -> String {
        path.map(String.init).joined(separator: ".")
    }
}

private extension Array where Element == TextUnit {
    mutating func appendIfNotEmpty(_ text: String, at path: [Int]) {
        if !text.isEmpty { append(TextUnit(path: path, text: text)) }
    }
}

/// 解析结果。
public struct ParsedDocument: Hashable, Sendable {
    public let metadata: DocumentMetadata
    public let blocks: [MarkdownBlock]
    /// 所有标题，按出现顺序。
    public let outline: [OutlineEntry]
    /// 所有可定位的文本单元，按出现顺序。
    public let textUnits: [TextUnit]
    /// 每个块的源码位置，键是 `BlockPath.id(_:)`。
    public let spans: [String: SourceSpan]

    public init(metadata: DocumentMetadata, blocks: [MarkdownBlock], spans: [String: SourceSpan]) {
        self.metadata = metadata
        self.blocks = blocks
        self.spans = spans

        var outline: [OutlineEntry] = []
        var units: [TextUnit] = []
        Self.walk(blocks) { block, path in
            switch block {
            case .heading(let level, let id, let inlines):
                // 大纲只排得出纯文字：公式写出原文
                outline.append(OutlineEntry(id: id, level: level, text: inlines.readableText, path: path))
                units.appendIfNotEmpty(inlines.plainText, at: path)
            case .paragraph(let inlines):
                units.appendIfNotEmpty(inlines.plainText, at: path)
            case .code, .table, .html:
                units.appendIfNotEmpty(block.plainText, at: path)
            case .divider, .quote, .list, .callout:
                break
            }
        }
        self.outline = outline
        self.textUnits = units
    }

    public func span(at path: [Int]) -> SourceSpan? {
        spans[BlockPath.id(path)]
    }

    /// `#标题` 这样的页内链接落到哪个标题。找不到返回 `nil`。
    public func resolveAnchor(_ destination: String) -> OutlineEntry? {
        guard destination.hasPrefix("#") else { return nil }
        let id = String(destination.dropFirst()).removingPercentEncoding ?? ""
        guard !id.isEmpty else { return nil }
        return outline.first { $0.id.caseInsensitiveCompare(id) == .orderedSame }
    }

    /// 深度优先遍历所有块，嵌套的也在内。
    public func walk(_ visit: (MarkdownBlock, [Int]) -> Void) {
        Self.walk(blocks, visit)
    }

    private static func walk(_ blocks: [MarkdownBlock], _ visit: (MarkdownBlock, [Int]) -> Void) {
        for (i, block) in blocks.enumerated() {
            descend(block, at: [i], visit)
        }
    }

    private static func descend(_ block: MarkdownBlock, at path: [Int], _ visit: (MarkdownBlock, [Int]) -> Void) {
        visit(block, path)
        switch block {
        case .quote(let children):
            for (j, child) in children.enumerated() {
                descend(child, at: path + [j], visit)
            }
        case .callout(let callout):
            // 和引用一样，里面的块直接按序号数
            for (j, child) in callout.children.enumerated() {
                descend(child, at: path + [j], visit)
            }
        case .list(_, _, let items):
            for (k, item) in items.enumerated() {
                for (b, child) in item.blocks.enumerated() {
                    descend(child, at: path + [k, b], visit)
                }
            }
        case .heading, .paragraph, .code, .table, .divider, .html:
            break
        }
    }
}
