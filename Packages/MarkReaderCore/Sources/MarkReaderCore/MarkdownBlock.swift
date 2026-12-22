import Foundation

/// 一个块级元素。列表、引用和提示框可以嵌套，其余都是叶子。
public enum MarkdownBlock: Hashable, Sendable {
    /// - `id` 是页内锚点用的标识，按 GitHub 的规则由标题文字生成，重复的加 `-1`、`-2`。
    case heading(level: Int, id: String, inlines: [InlineNode])
    /// 段落里可以有图片，图片和文字按原顺序排。
    case paragraph([InlineNode])
    case code(language: String?, code: String)
    case quote([MarkdownBlock])
    /// Obsidian 的提示框：引用的第一行是 `[!类型]`。里面的块照常解析。
    case callout(MarkdownCallout)
    /// - `tight`：紧凑的列表项之间不留空行，排得紧一些。
    case list(ListKind, tight: Bool, items: [ListItem])
    case table(MarkdownTable)
    case divider
    /// 整块的原始 HTML，按原文显示。
    case html(String)
}

public struct MarkdownCallout: Hashable, Sendable {
    /// 类型后面的折叠标记
    public enum Folding: Hashable, Sendable {
        /// 什么都不带：一直是展开的，不能收起
        case fixed
        /// 带 `+`：展开着，可以点标题收起
        case expanded
        /// 带 `-`：收起着，可以点标题展开
        case collapsed
    }
    /// 小写的类型名，如 `note`、`tip`。认不认识由界面决定，这里原样给出。
    public let type: String
    /// `[!类型]` 后面同一行的文字；没写就是 `nil`
    public let title: String?
    public let folding: Folding
    /// 提示框里的块。标题所在那一行的后续内容是其中的第一段。
    public let children: [MarkdownBlock]

    public init(type: String, title: String?, folding: Folding, children: [MarkdownBlock]) {
        self.type = type
        self.title = title
        self.folding = folding
        self.children = children
    }
}

public struct ListItem: Hashable, Sendable {
    /// 任务列表项的勾选状态；`nil` 是普通项。
    public let checkbox: Bool?
    /// 第一块必定是 `paragraph`。以代码块或子列表开头的列表项，前面补一个空段落。
    public var blocks: [MarkdownBlock]

    public init(checkbox: Bool?, blocks: [MarkdownBlock]) {
        self.checkbox = checkbox
        self.blocks = blocks
    }
}

public enum ListKind: Hashable, Sendable {
    case unordered
    /// - `delimiter`：编号后面的分隔符，`.` 或 `)`。
    case ordered(start: Int, delimiter: Character)
}

public struct MarkdownTable: Hashable, Sendable {
    /// 每列一个，列数不够的行已由解析器用空单元格补齐，所以每行的单元格数都等于 `alignments.count`。
    public let alignments: [ColumnAlignment]
    public let head: [[InlineNode]]
    public let body: [[[InlineNode]]]

    public init(alignments: [ColumnAlignment], head: [[InlineNode]], body: [[[InlineNode]]]) {
        self.alignments = alignments
        self.head = head
        self.body = body
    }
}

public enum ColumnAlignment: Hashable, Sendable {
    case leading, center, trailing
}

public extension MarkdownBlock {
    /// 纯文本，供搜索用。
    var plainText: String {
        switch self {
        case .heading(_, _, let inlines), .paragraph(let inlines):
            return inlines.plainText
        case .code(_, let code):
            return code
        case .quote(let children):
            return children.map(\.plainText).joined(separator: "\n")
        case .callout(let callout):
            return (callout.title ?? "") + callout.children.map(\.plainText).joined(separator: "\n")
        case .list(_, _, let items):
            return items.map { $0.blocks.map(\.plainText).joined(separator: "\n") }.joined(separator: "\n")
        case .table(let table):
            return (table.head + table.body.flatMap { $0 }).map(\.plainText).joined(separator: "\n")
        case .divider:
            return ""
        case .html(let html):
            return html
        }
    }
}
