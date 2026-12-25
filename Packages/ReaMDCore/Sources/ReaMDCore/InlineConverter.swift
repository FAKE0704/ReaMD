import Foundation
import Markdown

/// 把 swift-markdown 的行内节点转成 `InlineNode`。引擎不认识 Obsidian 的双链和数学公式，在这里顺带认出来。
struct InlineConverter {
    private let source: SourceLines
    /// 画不出来的公式不算公式，照原文显示；不问就都算
    private let rendersMath: ((String) -> Bool)?
    /// 正在转换的这一块里的公式（见 `MathScanner`）
    private var maths: [MathScanner.Match] = []

    init(source: SourceLines, rendersMath: ((String) -> Bool)? = nil) {
        self.source = source
        self.rendersMath = rendersMath
    }

    /// - Parameter unescapingPipes: 表格单元格里 `\|` 是转义的竖线，公式里换回 `|`
    mutating func convert(_ children: MarkupChildren, unescapingPipes: Bool = false) -> [InlineNode] {
        InlineNormalizer.resolve(scanned(children, unescapingPipes: unescapingPipes))
    }

    /// 拍平成中间态，并把公式、双链和嵌入认出来
    mutating func scanned(_ children: MarkupChildren, unescapingPipes: Bool = false) -> [RawInline] {
        maths = MathScanner.find(in: children, source: source, unescapingPipes: unescapingPipes).filter(rendered)
        return ObsidianLinkScanner.scan(raw(children))
    }

    private func rendered(_ match: MathScanner.Match) -> Bool {
        rendersMath?(match.latex) ?? true
    }

    /// 一串兄弟节点。换行节点没有源码位置，靠它前后的节点看它在不在公式里面。
    private func raw(_ children: MarkupChildren) -> [RawInline] {
        let nodes = Array(children)
        var out: [RawInline] = []
        for (index, node) in nodes.enumerated() {
            if node is SoftBreak || node is LineBreak, insideMath(nodes, around: index) { continue }
            out.append(contentsOf: raw(node))
        }
        return out
    }

    /// `nodes[index]` 是个换行：它前后的两个节点之间是不是落在一个公式里面
    private func insideMath(_ nodes: [Markup], around index: Int) -> Bool {
        guard !maths.isEmpty,
              let before = nodes[..<index].last(where: { $0.range != nil }),
              let after = nodes[(index + 1)...].first(where: { $0.range != nil }),
              let before = span(of: before), let after = span(of: after) else { return false }
        return maths.contains { $0.lower < after.lower && before.upper < $0.upper }
    }

    /// 节点真正占的那一段。文字节点的范围引擎有时报得不准，按对齐的结果算（见 `SourceLines.alignment`）。
    private func span(of node: Markup) -> SourceSpan? {
        guard let range = node.range else { return nil }
        if let text = node as? Text {
            let aligned = source.alignment(of: text.string, at: range.lowerBound)
            if let line = aligned.line, let bytes = aligned.span {
                return SourceSpan(lower: SourcePosition(line: line, column: bytes.lowerBound + 1),
                                  upper: SourcePosition(line: line, column: bytes.upperBound + 1))
            }
        }
        return SourceSpan(lower: SourcePosition(range.lowerBound), upper: SourcePosition(range.upperBound))
    }

    private func raw(_ markup: Markup) -> [RawInline] {
        // 整个落在公式里的节点不留：公式是一个整体，内容回源文件取。开头、结尾所在的文字节点另有安排（`pieces`）。
        if let range = markup.range,
           maths.contains(where: { $0.contains(range) && $0.open.node != range.lowerBound && $0.close.node != range.lowerBound }) {
            return []
        }
        switch markup {
        case let text as Text:
            // 哪些字符是反斜杠转义出来的，解析结果里看不出来，得对照源文件数一遍
            let location = text.range?.lowerBound
            let alignment = location.map { source.alignment(of: text.string, at: $0) } ?? TextAlignment(offsets: [], escaped: [], span: nil)
            return pieces(of: text.string, alignment: alignment, at: location)
        case is SoftBreak:
            return [.softBreak]
        case is LineBreak:
            return [.lineBreak]
        case let code as InlineCode:
            return [.code(code.code)]
        case is Emphasis:
            return wrapping({ .emphasis($0) }, markup)
        case is Strong:
            return wrapping({ .strong($0) }, markup)
        case is Strikethrough:
            return wrapping({ .strikethrough($0) }, markup)
        case let link as Link:
            return wrapping({ .link(link.destination ?? "", $0) }, markup)
        case let image as Image:
            return [.image(image.source ?? "", alt(of: image))]
        case let html as InlineHTML:
            // 标签一律去掉，内容保留；换行标签当硬换行
            return HTMLText.isLineBreak(html.rawHTML) ? [.lineBreak] : []
        case is InlineAttributes:
            return raw(markup.children)
        default:
            let text = (markup as? PlainTextConvertibleMarkup)?.plainText ?? markup.format()
            return text.isEmpty ? [] : [.text(text, escaped: [])]
        }
    }

    /// 图片的 alt 本来就是纯文本，里面就算写了双链、公式也照原文显示
    private func alt(of image: Image) -> String {
        InlineNormalizer.resolve(raw(image.children)).plainText
    }

    /// 格式节点包住它的子节点。公式从里面跨出去时（`$a *b$ c*`），它的开头落在了公式里，包不住了，只留子节点；
    /// 公式整个在它里面的照常包着（`**$x$**`）。
    private func wrapping(_ wrap: ([RawInline]) -> RawInline, _ markup: Markup) -> [RawInline] {
        let children = raw(markup.children)
        guard let range = markup.range, maths.contains(where: { $0.overlaps(range) && !$0.fits(inside: range) }) else {
            return [wrap(children)]
        }
        return children
    }

    /// 文字节点按公式切开。公式的开头、结尾各落在一个文字节点上；别的节点要么整个在公式里（上面已经不留了），要么整个在外面。
    private func pieces(of string: String, alignment: TextAlignment, at location: SourceLocation?) -> [RawInline] {
        guard let location else { return string.isEmpty ? [] : [.text(string, escaped: alignment.escaped)] }
        let chars = Array(string)
        var out: [RawInline] = []
        var cursor = 0
        for match in maths where match.open.node == location || match.close.node == location {
            if match.open.node == location {
                if let piece = RawInline.text(chars, escaped: alignment.escaped, from: cursor, to: match.open.index) {
                    out.append(piece)
                }
                // 结尾在后面的节点里时，这个节点剩下的都在公式里
                cursor = chars.count
            }
            if match.close.node == location {
                out.append(.math(latex: match.latex, display: match.display))
                cursor = match.close.index + match.width
            }
        }
        if let piece = RawInline.text(chars, escaped: alignment.escaped, from: cursor, to: chars.count) {
            out.append(piece)
        }
        return out
    }
}

/// 解析的中间态：软换行还没落成文字。
indirect enum RawInline {
    /// `escaped` 是其中由反斜杠转义出来的字符的下标，认双链时要看（见 `SourceLines.escapedOffsets`）
    case text(String, escaped: Set<Int>)
    case lineBreak
    case code(String)
    case softBreak
    case emphasis([RawInline])
    case strong([RawInline])
    case strikethrough([RawInline])
    case link(String, [RawInline])
    case image(String, String)
    /// 双链，`children` 是 `|` 后面的显示文字
    case wikilink(target: String, children: [RawInline])
    /// 嵌入，`argument` 是 `|` 后面的参数
    case embed(target: String, argument: String?)
    /// 数学公式，`display` 是 `$$…$$`
    case math(latex: String, display: Bool)
}

extension RawInline {
    /// 文字节点切出 `[start, end)` 这一段，转义出来的字符下标跟着挪；空的不给
    static func text(_ chars: [Character], escaped: Set<Int>, from start: Int, to end: Int) -> RawInline? {
        guard start < end else { return nil }
        let rebased = Set(escaped.filter { start <= $0 && $0 < end }.map { $0 - start })
        return .text(String(chars[start..<end]), escaped: rebased)
    }
}

/// 认出 Obsidian 的双链 `[[目标|显示文字]]` 和嵌入 `![[目标|参数]]`。
///
/// 引擎把双链当成普通文字，中间夹着 emphasis 之类的格式时还会切成几个节点，所以在拍平的 RawInline 序列上扫：
/// 遇到没转义的 `[[` 就往后找 `]]`，可以一路跨过后面的文字节点。目标（`|` 前面）只能有文字，显示文字可以有格式。
/// 目标里出现了别的节点、括号里换行、嵌套的方括号、括号没闭合，都当普通文字留着。
///
/// 前面紧挨着 `!` 的 `[[` 是嵌入：目标里不能有格式，括号必须落在同一个文字节点里。再前面的字符不管是什么都不算，
/// `!![[x]]` 是「!」加一个嵌入，和 Obsidian 一致。
enum ObsidianLinkScanner {
    static func scan(_ items: [RawInline]) -> [RawInline] {
        let items = items.map(container)
        let matches = find(in: items)
        return matches.isEmpty ? items : apply(items, matches)
    }

    /// 嵌套在格式节点里的双链，在它自己那一层认
    private static func container(_ item: RawInline) -> RawInline {
        switch item {
        case .emphasis(let children): return .emphasis(scan(children))
        case .strong(let children): return .strong(scan(children))
        case .strikethrough(let children): return .strikethrough(scan(children))
        case .link(let destination, let children): return .link(destination, scan(children))
        case .text, .lineBreak, .softBreak, .code, .image, .wikilink, .embed, .math: return item
        }
    }

    /// 一个链接在序列里占的范围：从 `start` 所在文字节点的那个字符起，到 `end` 所在文字节点的那个字符之前止
    private struct Match {
        let link: RawInline
        let start: Position
        let end: Position
    }

    private struct Position {
        let item: Int
        let offset: Int
    }

    private static func find(in items: [RawInline]) -> [Match] {
        var texts: [[Character]?] = []
        var escapes: [Set<Int>] = []
        for item in items {
            if case .text(let string, let escaped) = item {
                texts.append(Array(string))
                escapes.append(escaped)
            } else {
                texts.append(nil)
                escapes.append([])
            }
        }
        var matches: [Match] = []
        var item = 0
        var offset = 0
        while item < items.count {
            guard let chars = texts[item],
                  let open = openBracket(in: chars, from: offset, escaped: escapes[item]) else {
                item += 1
                offset = 0
                continue
            }
            if open > 0, chars[open - 1] == "!", !escapes[item].contains(open - 1) {
                // 前面紧挨着 `!`：按嵌入读，读不成也不当双链
                if let (embed, end) = readEmbed(chars, from: open + 2) {
                    matches.append(Match(link: embed, start: Position(item: item, offset: open - 1), end: Position(item: item, offset: end)))
                    offset = end
                } else {
                    offset = open + 2
                }
                continue
            }
            guard let (link, end) = read(items, texts: texts, escapes: escapes, item: item, open: open) else {
                offset = open + 1
                continue
            }
            matches.append(Match(link: link, start: Position(item: item, offset: open), end: end))
            item = end.item
            offset = end.offset
        }
        return matches
    }

    /// 从 `offset` 起第一个没转义的 `[[` 的位置
    private static func openBracket(in chars: [Character], from offset: Int, escaped: Set<Int>) -> Int? {
        guard offset < chars.count - 1 else { return nil }
        return (offset..<(chars.count - 1)).first {
            chars[$0] == "[" && chars[$0 + 1] == "[" && !escaped.contains($0) && !escaped.contains($0 + 1)
        }
    }

    /// 从 `open` 处的 `[[` 往后读一个链接。读不成返回 `nil`，原样留作文字。
    private static func read(_ items: [RawInline], texts: [[Character]?], escapes: [Set<Int>], item start: Int, open: Int)
        -> (link: RawInline, end: Position)? {
        var target = ""
        var children: [RawInline] = []
        var inAlias = false
        var item = start
        var chars = texts[item] ?? []
        var offset = open + 2
        // 当前这段文字从哪儿起还没交出去
        var segment = offset
        while true {
            while offset < chars.count {
                let character = chars[offset]
                if character == "]", offset + 1 < chars.count, chars[offset + 1] == "]" {
                    if inAlias {
                        append(RawInline.text(chars, escaped: escapes[item], from: segment, to: offset), to: &children)
                    } else {
                        target += String(chars[segment..<offset])
                    }
                    guard let name = trimmed(target) else { return nil }
                    return (.wikilink(target: name, children: trimmedAlias(children)), Position(item: item, offset: offset + 2))
                }
                if character == "|", !inAlias {
                    target += String(chars[segment..<offset])
                    inAlias = true
                    offset += 1
                    segment = offset
                    continue
                }
                // 目标或显示文字里有方括号：嵌套的 `[[`、落单的 `[` `]` 都不成
                if character == "[" || character == "]" { return nil }
                offset += 1
            }
            // 这个文字节点到头了，交出去，接着看下一个节点
            if inAlias {
                append(RawInline.text(chars, escaped: escapes[item], from: segment, to: chars.count), to: &children)
            } else {
                target += String(chars[segment...])
            }
            var moved = false
            advance: while item + 1 < items.count {
                item += 1
                switch items[item] {
                case .text:
                    chars = texts[item] ?? []
                    offset = 0
                    segment = 0
                    moved = true
                    break advance
                case .softBreak, .lineBreak:
                    return nil
                case .emphasis, .strong, .strikethrough, .link, .wikilink, .embed, .code, .image, .math:
                    // 目标只能有文字；显示文字里的格式节点原样收下
                    guard inAlias else { return nil }
                    children.append(items[item])
                }
            }
            if !moved { return nil }
        }
    }

    /// 在同一个文字节点里读一个嵌入：从 `from`（`[[` 之后）到 `]]`，中间第一个 `|` 前是目标、后面是参数。
    /// 读不成返回 `nil`，原样留作文字。
    private static func readEmbed(_ chars: [Character], from start: Int) -> (embed: RawInline, end: Int)? {
        var target: [Character] = []
        var argument: [Character]?
        var offset = start
        while offset < chars.count {
            let character = chars[offset]
            if character == "]", offset + 1 < chars.count, chars[offset + 1] == "]" {
                guard let name = trimmed(String(target)) else { return nil }
                return (.embed(target: name, argument: argument.flatMap { trimmed(String($0)) }), offset + 2)
            }
            if character == "|", argument == nil {
                argument = []
            } else if character == "[" || character == "]" {
                return nil
            } else if argument != nil {
                argument?.append(character)
            } else {
                target.append(character)
            }
            offset += 1
        }
        return nil
    }

    /// 去掉首尾空白；空了就是 `nil`
    private static func trimmed(_ string: String) -> String? {
        let trimmed = string.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func append(_ piece: RawInline?, to children: inout [RawInline]) {
        if let piece { children.append(piece) }
    }

    /// 显示文字两头的空白去掉；去空了的文字节点也不留
    private static func trimmedAlias(_ children: [RawInline]) -> [RawInline] {
        var children = children
        while case .text(let string, let escaped)? = children.first {
            let dropped = string.prefix(while: \.isWhitespace).count
            guard let kept = RawInline.text(Array(string), escaped: escaped, from: dropped, to: string.count) else {
                children.removeFirst()
                continue
            }
            children[0] = kept
            break
        }
        while case .text(let string, let escaped)? = children.last {
            let kept = string.count - string.reversed().prefix(while: \.isWhitespace).count
            if let piece = RawInline.text(Array(string), escaped: escaped, from: 0, to: kept) {
                children[children.count - 1] = piece
            } else {
                children.removeLast()
            }
            break
        }
        return children
    }

    /// 把找到的链接换进序列里：链接前面的文字、链接、链接后面的文字依次排好；
    /// 链接跨过去的中间节点整个去掉，结束的那个节点从 `]]` 之后接着输出
    private static func apply(_ items: [RawInline], _ matches: [Match]) -> [RawInline] {
        var out: [RawInline] = []
        var next = 0
        var item = 0
        // 当前文字节点里已经交出去到哪儿
        var emitted = 0
        while item < items.count {
            guard case .text(let string, let escaped) = items[item] else {
                out.append(items[item])
                item += 1
                emitted = 0
                continue
            }
            let chars = Array(string)
            if next < matches.count, matches[next].start.item == item {
                let match = matches[next]
                append(RawInline.text(chars, escaped: escaped, from: emitted, to: match.start.offset), to: &out)
                out.append(match.link)
                next += 1
                emitted = match.end.offset
                item = match.end.item
                continue
            }
            append(RawInline.text(chars, escaped: escaped, from: emitted, to: chars.count), to: &out)
            item += 1
            emitted = 0
        }
        return out
    }
}

/// 把软换行落成文字：两侧都是中文就不留空格，其余留一个空格。再把相邻的文本合并。
enum InlineNormalizer {
    static func resolve(_ raw: [RawInline]) -> [InlineNode] {
        let visible = raw.flatMap(visibleCharacters)
        var cursor = 0
        return build(raw, visible: visible, cursor: &cursor)
    }

    /// 按阅读顺序排出的每个可见字符；图片、嵌入、硬换行和公式各算一个占位符。
    private static func visibleCharacters(_ raw: RawInline) -> [Character] {
        switch raw {
        case .text(let string, _), .code(let string):
            return Array(string)
        case .lineBreak, .image, .embed, .math:
            return ["\u{0}"]
        case .softBreak:
            return []
        case .emphasis(let children), .strong(let children), .strikethrough(let children), .link(_, let children),
             .wikilink(_, let children):
            return children.flatMap(visibleCharacters)
        }
    }

    private static func build(_ raw: [RawInline], visible: [Character], cursor: inout Int) -> [InlineNode] {
        var out: [InlineNode] = []
        for item in raw {
            switch item {
            case .text(let string, _):
                cursor += string.count
                out.append(.text(string))
            case .code(let string):
                cursor += string.count
                out.append(.code(string))
            case .lineBreak:
                cursor += 1
                out.append(.lineBreak)
            case .image(let source, let alt):
                cursor += 1
                out.append(.image(source: source, alt: alt))
            case .embed(let target, let argument):
                cursor += 1
                out.append(.embed(target: target, argument: argument))
            case .math(let latex, let display):
                cursor += 1
                out.append(.math(latex: latex, display: display))
            case .softBreak:
                let before = cursor > 0 ? visible[cursor - 1] : nil
                let after = cursor < visible.count ? visible[cursor] : nil
                if let before, let after, CJKText.isWide(before), CJKText.isWide(after) { continue }
                out.append(.text(" "))
            case .emphasis(let children):
                let inner = build(children, visible: visible, cursor: &cursor)
                if !inner.isEmpty { out.append(.emphasis(inner)) }
            case .strong(let children):
                let inner = build(children, visible: visible, cursor: &cursor)
                if !inner.isEmpty { out.append(.strong(inner)) }
            case .strikethrough(let children):
                let inner = build(children, visible: visible, cursor: &cursor)
                if !inner.isEmpty { out.append(.strikethrough(inner)) }
            case .link(let destination, let children):
                let inner = build(children, visible: visible, cursor: &cursor)
                if !inner.isEmpty { out.append(.link(destination: destination, children: inner)) }
            case .wikilink(let target, let children):
                // 没写显示文字的也照给，由界面按目标推一个出来
                out.append(.wikilink(target: target, children: build(children, visible: visible, cursor: &cursor)))
            }
        }
        return mergeTexts(out)
    }

    private static func mergeTexts(_ nodes: [InlineNode]) -> [InlineNode] {
        var out: [InlineNode] = []
        for node in nodes {
            if case .text(let next) = node, let last = out.last, case .text(let previous) = last {
                out[out.count - 1] = .text(previous + next)
            } else {
                out.append(node)
            }
        }
        return out
    }
}
