import Foundation
import Markdown

/// 把 swift-markdown 的块级节点转成 `MarkdownBlock`，顺带记下每个块的源码位置。
struct BlockConverter {
    private let lines: SourceLines
    private let lineOffset: Int
    /// 改写过脚注定义行的正文，换算源码位置时要把改动扣掉
    private let escaped: FootnoteEscaper.Result
    /// 行内内容要对照源文件，才知道哪些字符是转义出来的
    private var inlines: InlineConverter
    private(set) var spans: [String: SourceSpan] = [:]
    /// 当前块在结果里的路径，子块在它的基础上往下数。
    private var path: [Int] = []

    init(escaped: FootnoteEscaper.Result, lineOffset: Int, rendersMath: ((String) -> Bool)? = nil) {
        self.escaped = escaped
        let lines = SourceLines(escaped.text)
        self.lines = lines
        self.lineOffset = lineOffset
        self.inlines = InlineConverter(source: lines, rendersMath: rendersMath)
    }

    /// - Parameter newPath: 这个块在结果里的路径。
    /// - Returns: `nil` 表示这个块不进结果，比如只剩注释的 HTML 块。
    mutating func convert(_ markup: Markup, path newPath: [Int]) -> MarkdownBlock? {
        path = newPath
        guard let block = block(markup) else { return nil }
        if let span = span(of: markup) { spans[BlockPath.id(newPath)] = span }
        return block
    }

    // MARK: 各类块

    private mutating func block(_ markup: Markup) -> MarkdownBlock? {
        switch markup {
        case let heading as Heading:
            return .heading(level: heading.level, id: "", inlines: inlines.convert(heading.children))
        case let paragraph as Paragraph:
            return .paragraph(inlines.convert(paragraph.children))
        case let code as CodeBlock:
            let language = code.language?.split(whereSeparator: \.isWhitespace).first.map(String.init)
            return .code(language: language, code: SourceText.droppingTrailingNewline(code.code))
        case let quote as BlockQuote:
            if let callout = callout(quote) { return .callout(callout) }
            return .quote(childBlocks(of: quote))
        case let list as OrderedList:
            let kind = ListKind.ordered(start: Int(list.startIndex), delimiter: orderedDelimiter(of: list))
            return .list(kind, tight: !isLoose(list), items: listItems(of: list))
        case let list as UnorderedList:
            return .list(.unordered, tight: !isLoose(list), items: listItems(of: list))
        case let table as Table:
            return .table(self.table(table))
        case is ThematicBreak:
            return .divider
        case let html as HTMLBlock:
            let raw = SourceText.droppingTrailingNewline(html.rawHTML)
            return HTMLText.isHiddenBlock(raw) ? nil : .html(raw)
        default:
            // swift-markdown 自己的扩展节点（指令、Doxygen 命令等）不认识，按纯文本段落兜底
            let text = ((markup as? PlainTextConvertibleMarkup)?.plainText ?? markup.format())
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : .paragraph([.text(text)])
        }
    }

    private mutating func childBlocks(of container: Markup) -> [MarkdownBlock] {
        let base = path
        var out: [MarkdownBlock] = []
        for child in container.children {
            if let block = convert(child, path: base + [out.count]) { out.append(block) }
        }
        return out
    }

    // MARK: 提示框

    /// 引用是提示框的条件：第一段的开头（也是引用第一行的开头）是没转义的 `[!类型]`。
    /// 标题是这一行剩下的文字；第一段余下的行是提示框的第一块，引用里其余的块跟在后面。
    private mutating func callout(_ quote: BlockQuote) -> MarkdownCallout? {
        let base = path
        let blocks = Array(quote.children)
        // 文字节点必须正好从段落开头起：`<b>[!note]` 这样的不算
        guard let paragraph = blocks.first as? Paragraph, let first = Array(paragraph.children).first as? Text,
              first.range?.lowerBound == paragraph.range?.lowerBound else { return nil }
        let raw = inlines.scanned(paragraph.children)
        guard case .text(let string, let escaped)? = raw.first, !escaped.contains(0),
              let marker = CalloutMarker.parse(string) else { return nil }

        // 第一行到第一个换行为止，去掉标记就是标题；行内格式丢掉，只留文字
        let lineBreak = raw.firstIndex { item in
            switch item {
            case .softBreak, .lineBreak: return true
            default: return false
            }
        }
        var titleNodes = Array(raw.prefix(lineBreak ?? raw.count))
        titleNodes[0] = RawInline.text(String(marker.title), escaped: [])
        let title = InlineNormalizer.resolve(titleNodes).readableText.trimmingCharacters(in: .whitespaces)

        var children: [MarkdownBlock] = []
        if let lineBreak {
            let remainder = InlineNormalizer.resolve(Array(raw[(lineBreak + 1)...]))
            if !remainder.isEmpty {
                children.append(.paragraph(remainder))
                // 余下的这一段沿用整个第一段的源码位置，标记那一行也算在它头上
                if let span = span(of: paragraph) { spans[BlockPath.id(base + [0])] = span }
            }
        }
        for child in blocks.dropFirst() {
            if let block = convert(child, path: base + [children.count]) { children.append(block) }
        }
        return MarkdownCallout(
            type: marker.type, title: title.isEmpty ? nil : title, folding: marker.folding, children: children)
    }

    private mutating func listItems(of list: ListItemContainer) -> [ListItem] {
        let base = path
        var out: [ListItem] = []
        // 解析器的 ListItem 和本包的 ListItem 同名，这里要写全
        for case let item as Markdown.ListItem in list.children {
            let itemPath = base + [out.count]
            path = itemPath
            let children = Array(item.children)
            // 模型约定项里第一块是段落；以代码块或子列表开头的项，前面补一个空段落
            let hasLeadingParagraph = children.first is Paragraph
            var blocks: [MarkdownBlock] = hasLeadingParagraph ? [] : [.paragraph([])]
            if !hasLeadingParagraph, let span = span(of: item) { spans[BlockPath.id(itemPath + [0])] = span }
            let shift = hasLeadingParagraph ? 0 : 1
            for (b, child) in children.enumerated() {
                if let block = convert(child, path: itemPath + [b + shift]) { blocks.append(block) }
            }
            out.append(ListItem(checkbox: item.checkbox.map { $0 == .checked }, blocks: blocks))
        }
        return out
    }

    private mutating func table(_ table: Table) -> MarkdownTable {
        // 表头本身是一行，没有嵌套的行
        MarkdownTable(
            alignments: (0..<table.maxColumnCount).map { index in
                index < table.columnAlignments.count ? ColumnAlignment(table.columnAlignments[index]) : .leading
            },
            head: Array(table.head.cells).map { cell($0) },
            body: Array(table.body.rows).map { Array($0.cells).map { cell($0) } })
    }

    private mutating func cell(_ cell: Table.Cell) -> [InlineNode] {
        // 单元格里的 `\|` 是被转义的竖线
        inlines.convert(cell.children, unescapingPipes: true)
    }

    // MARK: 列表的两个细节

    /// 列表松还是紧，CommonMark 的定义：相邻两项之间有空行，或者某一项里直接包含的两个块之间有空行。
    private func isLoose(_ list: ListItemContainer) -> Bool {
        let items = Array(list.children)
        return hasBlankLine(between: items) || items.contains { hasBlankLine(between: Array($0.children)) }
    }

    private func hasBlankLine(between blocks: [Markup]) -> Bool {
        zip(blocks, blocks.dropFirst()).contains { pair in
            guard let after = pair.1.range else { return false }
            return after.lowerBound.line > lastLine(pair.0) + 1
        }
    }

    /// 编号后面的分隔符是 `.` 还是 `)`。解析结果里没有，回源文件的第一项看一眼。
    private func orderedDelimiter(of list: OrderedList) -> Character {
        guard let first = Array(list.children).first, let range = first.range,
              let line = lines[range.lowerBound.line] else {
            return "."
        }
        let afterNumber = line.drop(while: { $0 == " " || $0 == "\t" }).drop(while: \.isNumber)
        return afterNumber.first == ")" ? ")" : "."
    }

    // MARK: 源码位置

    private func span(of markup: Markup) -> SourceSpan? {
        guard let range = markup.range else { return nil }
        return SourceSpan(
            lower: position(range.lowerBound),
            upper: position(range.upperBound))
    }

    /// 行号补上信息头的偏移，列号扣掉改写脚注定义时多出来的字节
    private func position(_ location: SourceLocation) -> SourcePosition {
        SourcePosition(
            line: location.line + lineOffset,
            column: escaped.originalColumn(location.column, onLine: location.line))
    }

    private func lastLine(_ markup: Markup) -> Int {
        guard let span = span(of: markup) else { return 0 }
        return span.lastLine
    }
}

private extension ColumnAlignment {
    init(_ alignment: Table.ColumnAlignment?) {
        switch alignment {
        case .left: self = .leading
        case .center: self = .center
        case .right: self = .trailing
        case nil: self = .leading
        }
    }
}

/// 引用开头的 `[!类型]`。类型是 ASCII 字母、数字、`-`、`_`；后面紧跟的 `-` 是收起，`+` 是展开，都不带就固定展开。
private struct CalloutMarker {
    let type: String
    let folding: MarkdownCallout.Folding
    /// 标记后面、同一行的文字
    let title: Substring

    static func parse(_ line: String) -> CalloutMarker? {
        guard line.hasPrefix("[!") else { return nil }
        let body = line.dropFirst(2)
        let name = body.prefix { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
        guard !name.isEmpty, name.endIndex < body.endIndex, body[name.endIndex] == "]" else { return nil }
        let rest = body.dropFirst(name.count + 1)
        let folding: MarkdownCallout.Folding
        switch rest.first {
        case "-": folding = .collapsed
        case "+": folding = .expanded
        default: folding = .fixed
        }
        return CalloutMarker(
            type: name.lowercased(),
            folding: folding,
            title: folding == .fixed ? rest : rest.dropFirst())
    }
}
