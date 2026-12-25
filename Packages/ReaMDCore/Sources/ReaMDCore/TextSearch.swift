import Foundation

/// 文内搜索的子串匹配。
public enum TextSearch {
    /// 查询至少这么多个字符才找：一个字符命中太多，对读者没有用。
    public static let minimumQueryLength = 2

    /// `query` 在 `text` 里的每一处：不区分大小写的子串匹配，互不重叠，按顺序。`query` 不足 2 个字符就没有。
    /// 只比大小写：变音符号、全角半角的不同算不同。
    public static func ranges(of query: String, in text: String) -> [Range<String.Index>] {
        guard query.count >= Self.minimumQueryLength else { return [] }
        var ranges: [Range<String.Index>] = []
        var start = text.startIndex
        while start < text.endIndex,
              let range = text.range(of: query, options: .caseInsensitive, range: start..<text.endIndex) {
            ranges.append(range)
            // 互不重叠：下一处从这一处的末尾接着找
            start = range.upperBound
        }
        return ranges
    }
}

/// 一处命中。
public struct SearchHit: Hashable, Sendable, Identifiable {
    /// 命中所在的块在文档里的路径（`BlockPath`）
    public let path: [Int]
    /// 在这个块里是第几处，从 0 起
    public let index: Int

    public var id: String { BlockPath.id(path) + "#" + String(index) }

    public init(path: [Int], index: Int) {
        self.path = path
        self.index = index
    }
}

public extension ParsedDocument {
    /// 文内搜索的全部命中，按阅读顺序。只在显示成文字的地方找，和界面画高亮的范围一一对应：
    /// 段落、标题每个文字片段里各自找（见 `inlineRuns`）；代码块、HTML 块整块找；
    /// 表格表头一行、正文一行行，从左到右，一个单元格一个单元格地找。
    /// 提示框的标题文字、列表项的勾选框不算。查询不足 2 个字符时没有命中。
    func search(_ query: String) -> [SearchHit] {
        guard query.count >= TextSearch.minimumQueryLength else { return [] }
        var hits: [SearchHit] = []
        walk { block, path in
            // 编号按块算：一个块里有几段文字、几个单元格，接着往下数
            var index = 0
            for piece in Self.searchablePieces(of: block) {
                for _ in TextSearch.ranges(of: query, in: piece) {
                    hits.append(SearchHit(path: path, index: index))
                    index += 1
                }
            }
        }
        return hits
    }

    /// 这个块里要找的几段文字，按阅读顺序。容器块自己没有文字，里面的块走到时各自算。
    private static func searchablePieces(of block: MarkdownBlock) -> [String] {
        switch block {
        case .heading(_, _, let inlines), .paragraph(let inlines):
            return inlines.inlineRuns.compactMap { run in
                if case .text(let nodes) = run { return nodes.plainText }
                return nil
            }
        case .code(_, let code):
            return [code]
        case .html(let html):
            return [html]
        case .table(let table):
            return table.head.map(\.plainText) + table.body.flatMap { $0.map(\.plainText) }
        case .divider, .quote, .list, .callout:
            return []
        }
    }
}
