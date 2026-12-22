import Foundation
import Markdown

/// 认出数学公式：`$…$` 是行内的，`$$…$$` 独占一行。规则照 Obsidian 的阅读视图：
///
/// - `\$` 是转义出来的美元号，不当定界符。
/// - 单个 `$`：开头后面、结尾前面都不能是空格或制表符，结尾后面不能是数字。所以 `AU$10`、`$100、$200` 不会被当成公式。
///   换行不查，行内公式可以跨行。
/// - `$$…$$` 没有这些限制，两头都是连着的两个 `$`。
/// - 行首独占一行的 `$$`（到换行为止再没有别的 `$`）另起一块公式，把上面的段落、引用截断：
///   前面没配上的 `$` 不会越过它去找结尾（Obsidian 的块规则，`interruptBlockquote` 这些）。
/// - 谁先出现谁赢。公式一开头就一直找到结尾，中间的 `*`、`_`、反引号、标签在引擎看来是格式，在公式里只是普通字符。
///   代码、图片这类不是文字的节点不参与，公式不会从它们里面的 `$` 开头。裸网址比公式先认，网址里的 `$` 不算。
/// - 找不到结尾的、内容是空的，都当普通文字。
///
/// 引擎把公式里的 `*b*`、`\{`、`<i>` 拆成了格式节点，从解析结果反推不回原文，所以内容回源文件取（`SourceLines.mathSource`）。
enum MathScanner {
    /// 一个公式
    struct Match {
        /// 定界符落在哪个文字节点、节点的第几个字符上，在解析文本里是哪一行哪一列
        struct Delimiter {
            /// 所在文字节点的起点，用它认节点
            let node: SourceLocation
            let index: Int
            /// 在解析文本里的位置：第几行，行内第几个字节（都从 1 起）
            let line: Int
            let column: Int
            /// 在首尾相接的那一串字符里的下标
            let streamIndex: Int

            var position: SourcePosition { SourcePosition(line: line, column: column) }
        }

        let open: Delimiter
        let close: Delimiter
        /// `$$…$$`
        let display: Bool
        /// 两个定界符之间的原文，去掉首尾空白
        let latex: String
        /// 整个公式（连定界符）在解析文本里占的范围，上界不含
        let lower: SourcePosition
        let upper: SourcePosition

        var width: Int { display ? 2 : 1 }

        /// `range` 整个在公式里面
        func contains(_ range: SourceRange) -> Bool {
            lower <= SourcePosition(range.lowerBound) && SourcePosition(range.upperBound) <= upper
        }

        /// 和 `range` 有交集
        func overlaps(_ range: SourceRange) -> Bool {
            lower < SourcePosition(range.upperBound) && SourcePosition(range.lowerBound) < upper
        }

        /// 公式在 `range` 里面开了头、到它外面才结尾
        func outgrows(_ range: SourceRange) -> Bool {
            let start = SourcePosition(range.lowerBound), end = SourcePosition(range.upperBound)
            return start < lower && lower < end && upper >= end
        }

        /// 公式整个在 `range` 里面
        func fits(inside range: SourceRange) -> Bool {
            SourcePosition(range.lowerBound) <= lower && upper <= SourcePosition(range.upperBound)
        }

        /// `position` 落在公式里面（连定界符）
        func covers(_ position: SourcePosition) -> Bool {
            lower <= position && position < upper
        }
    }

    /// 这一块的行内内容里的公式，按出现顺序，互不重叠。
    /// - Parameter unescapingPipes: 表格单元格里 `\|` 是转义的竖线，公式里换回 `|`。
    static func find(in children: MarkupChildren, source: SourceLines, unescapingPipes: Bool = false) -> [Match] {
        let stream = Stream(children, source: source)
        guard stream.hasDollar else { return [] }
        var finder = Finder(stream: stream, source: source, unescapingPipes: unescapingPipes)
        return finder.run()
    }

    // MARK: 行内内容排成一串

    /// 行内内容按阅读顺序排开：文字节点的字符首尾相接，换行节点算一个换行符。
    /// 代码、图片这类不是文字的节点不进来。
    private struct Stream {
        struct Piece {
            let text: String
            let escaped: Set<Int>
            /// 文字节点在解析文本里的起点；换行节点没有
            let start: SourceLocation?
            /// 文字节点和源文件的对应（`SourceLines.alignment`）
            let alignment: TextAlignment?
        }

        var pieces: [Piece] = []
        /// 每一行的行内内容从行内第几个字节起（从 0 起）。公式跨行时，中间各行从这里取到行尾，
        /// 引用的 `>`、列表的缩进不在里面。
        var lineStarts: [Int: Int] = [:]
        /// 有子节点的行内节点（强调、链接这些）占的范围
        var containers: [SourceRange] = []
        private(set) var hasDollar = false

        init(_ children: MarkupChildren, source: SourceLines) {
            collect(children, source: source)
        }

        private mutating func collect(_ children: MarkupChildren, source: SourceLines) {
            for node in children {
                // 图片的 alt 是纯文本，里面不认公式
                if node is Image { continue }
                if let text = node as? Text {
                    if text.string.isEmpty { continue }
                    let start = text.range?.lowerBound
                    let alignment = start.map { source.alignment(of: text.string, at: $0) }
                    pieces.append(Piece(text: text.string, escaped: alignment?.escaped ?? [], start: start, alignment: alignment))
                    hasDollar = hasDollar || text.string.contains("$")
                    // 引擎报的范围有时不准，按对齐的结果算
                    if let first = alignment?.span?.lowerBound, let line = alignment?.line {
                        lineStarts[line] = min(lineStarts[line] ?? .max, first)
                    }
                } else if node is SoftBreak || node is LineBreak {
                    pieces.append(Piece(text: "\n", escaped: [], start: nil, alignment: nil))
                } else if let range = node.range {
                    lineStarts[range.lowerBound.line] = min(lineStarts[range.lowerBound.line] ?? .max, range.lowerBound.column - 1)
                    if hasChildren(node) { containers.append(range) }
                }
                // 其余节点的文字都在子节点里，往下走
                collect(node.children, source: source)
            }
        }

        private func hasChildren(_ node: Markup) -> Bool {
            var children = node.children.makeIterator()
            return children.next() != nil
        }
    }

    private struct Finder {
        let stream: Stream
        let source: SourceLines
        let unescapingPipes: Bool
        /// 各个片段的字符首尾相接
        let chars: [Character]
        /// 其中转义出来的
        let escaped: Set<Int>
        /// 每个字符属于第几个片段、在片段里的下标
        let owners: [(piece: Int, index: Int)]

        init(stream: Stream, source: SourceLines, unescapingPipes: Bool) {
            self.stream = stream
            self.source = source
            self.unescapingPipes = unescapingPipes
            var chars: [Character] = []
            var escaped: Set<Int> = []
            var owners: [(piece: Int, index: Int)] = []
            for (p, piece) in stream.pieces.enumerated() {
                for (i, character) in piece.text.enumerated() {
                    if piece.escaped.contains(i) { escaped.insert(chars.count) }
                    chars.append(character)
                    owners.append((p, i))
                }
            }
            self.chars = chars
            self.escaped = escaped
            self.owners = owners
        }

        mutating func run() -> [Match] {
            var matches: [Match] = []
            var cursor = 0
            while let open = nextDollar(from: cursor) {
                // 读不成就从下一个字符接着找：`$$x$ y$` 里没配对的 `$$` 之后，`$x$` 还是公式
                if let match = read(open, after: matches) {
                    matches.append(match)
                    cursor = match.close.streamIndex + match.width
                } else {
                    cursor = open + 1
                }
            }
            return matches
        }

        private func at(_ index: Int) -> Character? {
            (0..<chars.count).contains(index) ? chars[index] : nil
        }

        /// 下标 `a`、`b` 是源文件里挨着的两个字符（同一个文字节点、没有别的夹在中间）；出了界不算
        private func adjacent(_ a: Int, _ b: Int) -> Bool {
            (0..<owners.count).contains(b) && owners[a].piece == owners[b].piece && owners[b].index == owners[a].index + 1
        }

        /// 从 `from` 起第一个没转义、也不在裸网址里的 `$`
        private func nextDollar(from start: Int) -> Int? {
            var index = start
            while index < chars.count {
                if chars[index] == "$", !escaped.contains(index) { return index }
                if ["https://", "http://"].contains(where: { matches($0, at: index) }) {
                    // 网址到下一个空白为止，和界面认裸网址的范围一样
                    while index < chars.count, !chars[index].isWhitespace { index += 1 }
                } else {
                    index += 1
                }
            }
            return nil
        }

        private func matches(_ pattern: String, at index: Int) -> Bool {
            pattern.count <= chars.count - index && zip(pattern, index..<chars.count).allSatisfy { $0 == chars[$1] }
        }

        /// 从 `open` 处的 `$` 读一个公式，`before` 是它前面已经认出来的公式。读不成返回 `nil`，原样留作文字。
        private func read(_ open: Int, after before: [Match]) -> Match? {
            let width = adjacent(open, open + 1) && at(open + 1) == "$" && !escaped.contains(open + 1) ? 2 : 1
            if width == 1, let next = at(open + width), next == " " || next == "\t" { return nil }
            guard let from = delimiter(at: open, width: width) else { return nil }

            var index = open + width
            var closing: Int?
            while index < chars.count {
                // 行首独占一行的 `$$` 另起一块，上面的行内公式到这里就找不到结尾了
                if width == 1, startsBlock(at: index) { break }
                if chars[index] == "$", !escaped.contains(index) {
                    if width == 2 {
                        if adjacent(index, index + 1), at(index + 1) == "$", !escaped.contains(index + 1) {
                            closing = index
                            break
                        }
                    } else if !isSpaceOrTab(at(index - 1)), !isDigit(at(index + 1)) {
                        closing = index
                        break
                    }
                }
                index += 1
            }
            guard let close = closing, let to = delimiter(at: close, width: width),
                  let latex = source.mathSource(from: from.position, width: width, to: to.position, lineStarts: stream.lineStarts,
                                                unescapingPipes: unescapingPipes) else { return nil }
            let match = Match(open: from, close: to, display: width == 2, latex: latex, lower: from.position,
                              upper: SourcePosition(line: to.line, column: to.column + width))
            // 格式的定界符比公式的开头先出现、公式又跨到格式外面：格式赢，这里不当公式。
            // 格式的开头已经落在前面某个公式里的不算：它已经输给了那个公式，赢不了这一个
            if stream.containers.contains(where: { range in
                match.outgrows(range) && !before.contains { $0.covers(SourcePosition(range.lowerBound)) }
            }) { return nil }
            return match
        }

        /// `index` 处是不是独占一行的公式 `$$…$$` 的开头：前面只有空格（或在行首），`$$` 后面这一行到换行前再没有 `$`。
        /// 照 Obsidian 的规矩，这样的 `$$` 另起一块公式，把上面的段落、引用截断，前面的行内公式不能越过它去找结尾。
        private func startsBlock(at index: Int) -> Bool {
            guard at(index) == "$", adjacent(index, index + 1), at(index + 1) == "$" else { return false }
            var before = index - 1
            while before >= 0, chars[before] == " " { before -= 1 }
            guard before < 0 || chars[before] == "\n" else { return false }
            var after = index + 2
            while after < chars.count, chars[after] != "\n" {
                if chars[after] == "$" { return false }
                after += 1
            }
            // 这一行还没完（没有换行）的不算：独占一行的块公式后面得换行
            return after < chars.count
        }

        /// `index` 处的定界符回源文件定位。换行片段、和源文件对不上的、源文件里那里不是 `$`（实体引用写出来的）都算不上。
        private func delimiter(at index: Int, width: Int) -> Match.Delimiter? {
            let (piece, offset) = owners[index]
            guard let start = stream.pieces[piece].start, let alignment = stream.pieces[piece].alignment,
                  let number = alignment.line, let byte = alignment.offsets[offset], let line = source[number] else { return nil }
            let bytes = Array(line.utf8)
            // `byte` 是行内的字节下标（从 0 起），列号从 1 起
            let column = byte + 1
            // 定界符要落在这一行里，源文件里也确实是连着的 `$`
            guard column - 1 + width <= bytes.count,
                  (0..<width).allSatisfy({ bytes[column - 1 + $0] == UInt8(ascii: "$") }) else { return nil }
            return Match.Delimiter(node: start, index: offset, line: number, column: column, streamIndex: index)
        }

        private func isSpaceOrTab(_ character: Character?) -> Bool {
            character == " " || character == "\t"
        }

        private func isDigit(_ character: Character?) -> Bool {
            character.map { (48...57).contains($0.asciiValue ?? 0) } ?? false
        }
    }
}
