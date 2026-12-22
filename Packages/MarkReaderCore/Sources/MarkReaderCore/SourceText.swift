import Foundation
import Markdown

/// 解析前对源文件做的统一，以及按行取正文。
enum SourceText {
    /// 去掉开头的 BOM，换行统一成 LF。`SourcePosition` 的行和列都按统一后的文本计。
    static func normalize(_ source: String) -> String {
        var text = source
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        if text.contains("\r\n") { text = text.replacingOccurrences(of: "\r\n", with: "\n") }
        if text.contains("\r") { text = text.replacingOccurrences(of: "\r", with: "\n") }
        return text
    }

    /// 去掉末尾的一个换行。
    static func droppingTrailingNewline(_ text: String) -> String {
        var text = text[...]
        if text.hasSuffix("\n") { text = text.dropLast() }
        return String(text)
    }
}

/// 引擎给出的一个文本节点和源文件的对应（见 `SourceLines.alignment(of:at:)`）。
struct TextAlignment {
    /// 每个字符在它所在那一行里的字节下标（从 0 起）。实体引用产出的几个字符都指向同一个 `&`；
    /// 从对不上的那个字符起往后都是 `nil`；这段文字在源文件里都找不到时全是 `nil`（长度还是字符数，可以按下标取）。
    let offsets: [Int?]
    /// 其中由反斜杠转义出来的字符的下标
    let escaped: Set<Int>
    /// 对得上的那一部分在源文件那一行里占的字节范围（从 0 起，上界不含）；一个都对不上是 `nil`
    let span: Range<Int>?
    /// 实际对上的那一行；和引擎报的行号不一定相同，一个都对不上是 `nil`
    let line: Int?

    init(offsets: [Int?], escaped: Set<Int>, span: Range<Int>? = nil, line: Int? = nil) {
        self.offsets = offsets
        self.escaped = escaped
        self.span = span
        self.line = line
    }
}

/// 正文按行切开。行号从 1 起，和 `SourcePosition.line` 一致。
struct SourceLines {
    private let lines: [Substring]

    init(_ text: String) {
        lines = text.split(separator: "\n", omittingEmptySubsequences: false)
    }

    subscript(line: Int) -> Substring? {
        (1...lines.count).contains(line) ? lines[line - 1] : nil
    }

    /// 其中由反斜杠转义出来的字符的下标（见 `alignment(of:at:)`）
    func escapedOffsets(of text: String, at location: SourceLocation) -> Set<Int> {
        alignment(of: text, at: location).escaped
    }

    /// `text` 是引擎给出的一个文本节点，引擎说它从 `location` 起。对照源文件走一遍，记下每个字符从源文件哪个字节来。
    ///
    /// 引擎吃掉了反斜杠，相邻的文字还会并成一个节点，从解析结果看不出 `\[[` 和 `[[` 的区别，只能回源文件看。
    /// 引擎报的起点有时不准：行首有空白的，起点落在行首；引用里没写 `>` 的续行，起点往右偏了前缀那么宽；
    /// 反斜杠硬换行后面那一行，行号报成了上一行。所以按报的位置一个字符都对不上时，再到这一行和上下各一行里
    /// 找这段文字真正在的位置。
    /// 源文件和文本对不上（有这里没料到的改写）就停在原地，后面的当作没有转义。
    func alignment(of text: String, at location: SourceLocation) -> TextAlignment {
        let characters = Array(text)
        guard !characters.isEmpty else { return TextAlignment(offsets: [], escaped: [], span: nil) }
        // 这一行、下一行、上一行，和各自从第几列（从 0 起）试起
        let candidates = [(location.line, location.column - 1), (location.line + 1, 0), (location.line - 1, 0)]
        var partial: (alignment: TextAlignment, aligned: Int)?
        for (number, column) in candidates {
            guard let line = self[number] else { continue }
            let source = Array(line.utf8)
            let reported = Self.align(characters, source, from: column, on: number)
            if reported.aligned == characters.count { return reported.alignment }
            // 报的位置上对上了一部分：引擎在这儿做了别的改写，就以它为准。
            // 但正好对到行尾、还有字剩在后面的，是报的起点往右偏了（引用里没写 > 的续行，
            // 列号带着 > 的宽度，12-21 在 Hoeffding 笔记上量的：`$$` 顶着行尾，从偏后的位置只对得上一个 `$）。
            // 这时起点不可信，接着往下从行首找整段都在的位置。
            if reported.aligned > 0, number == location.line,
               reported.alignment.span?.upperBound != source.count {
                return reported.alignment
            }
            // 一个都没对上，起点不对：从行首找这段文字的第一个字符在哪儿
            for start in 0..<source.count where Self.match(characters[0], source, at: start) != nil {
                let found = Self.align(characters, source, from: start, on: number)
                if found.aligned == characters.count { return found.alignment }
                if found.aligned > (partial?.aligned ?? 0) { partial = found }
            }
        }
        return partial?.alignment ?? TextAlignment(offsets: [Int?](repeating: nil, count: characters.count), escaped: [], span: nil)
    }

    /// 文本的每个字符从源文件第 `number` 行的 `start` 处起挨个对，走到对不上为止
    private static func align(_ characters: [Character], _ source: [UInt8], from start: Int, on number: Int)
        -> (alignment: TextAlignment, aligned: Int) {
        var offsets = [Int?](repeating: nil, count: characters.count)
        var escaped: Set<Int> = []
        var i = 0
        let first = max(0, min(start, source.count))
        var j = first
        while i < characters.count, j < source.count {
            if source[j] == Self.backslash, j + 1 < source.count, Self.escapable.contains(source[j + 1]) {
                // 转义对：反斜杠加一个 ASCII 标点，引擎只留下标点
                offsets[i] = j
                escaped.insert(i)
                j += 2
                i += 1
            } else if let end = Self.entityEnd(in: source, at: j),
                      let skip = (1...3).first(where: { Self.resyncs(characters, skipping: $0, from: i, source, after: end) }) {
                // 实体引用 `&amp;`：好几个字节只出一两个字符，文本跳到和源文件重新对得上的地方
                // 产出的那几个字符都指向源文件里的 `&`
                for k in 0..<skip { offsets[i + k] = j }
                i += skip
                j = end + 1
            } else {
                guard let next = Self.match(characters[i], source, at: j) else { break }
                offsets[i] = j
                j = next
                i += 1
            }
        }
        return (TextAlignment(offsets: offsets, escaped: escaped, span: i > 0 ? first..<j : nil, line: number), i)
    }

    /// 两个公式定界符之间的原文，去掉首尾空白；空了就是 `nil`。`open`、`close` 是定界符第一个 `$` 的位置。
    ///
    /// 同一行就直接切。跨行时中间各行从 `lineStarts` 记的位置取到行尾：引用的 `>`、列表的缩进在行的开头，不在内容里。
    /// 表格单元格里源文件的 `\|` 是被转义的竖线（否则会把格子切开），这里换回 `|`。
    func mathSource(from open: SourcePosition, width: Int, to close: SourcePosition, lineStarts: [Int: Int],
                    unescapingPipes: Bool) -> String? {
        // 定位出了岔子（结尾排在开头前面）就不当公式：下面的行范围容不下倒着的两头
        guard open < close else { return nil }
        var parts: [String]
        if open.line == close.line {
            parts = [slice(open.line, from: open.column - 1 + width, to: close.column - 1)]
        } else {
            parts = [slice(open.line, from: open.column - 1 + width, to: nil)]
            for line in (open.line + 1)..<close.line { parts.append(slice(line, from: lineStarts[line], to: nil)) }
            parts.append(slice(close.line, from: lineStarts[close.line], to: close.column - 1))
        }
        var text = parts.map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if unescapingPipes { text = text.replacingOccurrences(of: "\\|", with: "|") }
        return text.isEmpty ? nil : text
    }

    /// 第 `line` 行里第 `from` 个字节到第 `to` 个字节之前的文字（都从 0 起）。越界的部分不算，什么都没剩就是空串。
    private func slice(_ line: Int, from: Int?, to: Int?) -> String {
        guard let text = self[line] else { return "" }
        let bytes = Array(text.utf8)
        let start = max(0, from ?? 0), end = min(bytes.count, to ?? bytes.count)
        guard start < end else { return "" }
        return String(decoding: bytes[start..<end], as: UTF8.self)
    }

    private static let backslash = UInt8(ascii: "\\")
    private static let ampersand = UInt8(ascii: "&")
    private static let semicolon = UInt8(ascii: ";")
    /// CommonMark 里反斜杠能转义的只是 ASCII 标点
    private static let escapable: Set<UInt8> = Set("!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~".utf8)

    /// `&` 开头的实体引用到分号为止，名字最长 31 个字符；不是这个形状返回 `nil`。
    private static func entityEnd(in source: [UInt8], at start: Int) -> Int? {
        guard source[start] == ampersand else { return nil }
        for end in (start + 1)..<min(start + 33, source.count) {
            if source[end] == semicolon { return end }
            guard source[end] == UInt8(ascii: "#") || (0x30...0x7A).contains(source[end]) else { return nil }
        }
        return nil
    }

    /// 文本跳过 `skip` 个字符（实体产出的）之后，接下来两个字符是否和源文件分号之后的内容对得上
    private static func resyncs(_ characters: [Character], skipping skip: Int, from i: Int, _ source: [UInt8], after end: Int) -> Bool {
        var i = i + skip
        guard i < characters.count else { return false }
        var j = end + 1
        for _ in 0..<2 where i < characters.count {
            guard let next = match(characters[i], source, at: j) else { return false }
            j = next
            i += 1
        }
        return true
    }

    /// 文本的一个字符和源文件 `j` 处是否对得上，源文件允许以转义对的形式出现。对上就返回它在源文件里之后的下标。
    private static func match(_ character: Character, _ source: [UInt8], at j: Int) -> Int? {
        let bytes = Array(character.utf8)
        if source[j] == backslash, j + 1 < source.count, bytes == [source[j + 1]] { return j + 2 }
        guard j + bytes.count <= source.count, Array(source[j..<j + bytes.count]) == bytes else { return nil }
        return j + bytes.count
    }
}
