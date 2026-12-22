import Foundation

/// 解析引擎自带 GitHub 式脚注：文档里有定义行时，它把 `[^1]` 变成一个链接（目标只是脚注正文的第一行），
/// 还把定义行整个吃掉，直接用会丢内容。脚注暂不支持（见 docs/PRODUCT.md 候选池），所以这里让定义行
/// 当普通文字显示：在行首的 `[` 前面加一个反斜杠，它就不再是定义，渲染出来还是 `[^1]: 正文`。
/// 定义一消失，正文里的 `[^1]` 自然就是普通文字，正文一个字都不用动。
///
/// 转义和实体都骗不过它：它按「链接引用定义」的规矩先解码标签，再判断是不是 `^` 开头。
///
/// 对一行的改写：插进去的反斜杠在哪一列（改写后的坐标，从 1 起），以及原行长多少字节
private struct LineEdit {
    let insertedColumn: Int
    let originalByteCount: Int
}

/// 只认顶格或最多缩进三格的定义行，围栏代码里的不碰。
enum FootnoteEscaper {
    struct Result {
        let text: String
        /// 改写过的行
        private let edits: [Int: LineEdit]

        fileprivate init(text: String, edits: [Int: LineEdit]) {
            self.text = text
            self.edits = edits
        }

        /// 把改写后文本里的列换算回原文件的列：反斜杠不占位，行尾补的空格不算数
        func originalColumn(_ column: Int, onLine line: Int) -> Int {
            guard let edit = edits[line], column > edit.insertedColumn else { return column }
            return min(column - 1, edit.originalByteCount + 1)
        }
    }

    static func escape(_ text: String) -> Result {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)

        var output: [String] = []
        var edits: [Int: LineEdit] = [:]
        var fence: Fence?
        for (index, line) in lines.enumerated() {
            if let current = fence {
                if current.closes(line) { fence = nil }
                output.append(String(line))
            } else if let opening = Fence(opening: line) {
                fence = opening
                output.append(String(line))
            } else if definitionLabel(line) != nil {
                output.append(neutralized(line))
                edits[index + 1] = LineEdit(
                    insertedColumn: line.prefix(while: { $0 == " " }).count + 1,
                    originalByteCount: line.utf8.count)
            } else {
                output.append(String(line))
            }
        }
        return Result(text: output.joined(separator: "\n"), edits: edits)
    }

    // MARK: 定义行

    /// `[^标签]: 正文` 改成 `\[^标签]: 正文`。行尾补两个空格，连续几条定义才不会被并成一段。
    private static func neutralized(_ line: Substring) -> String {
        let bracket = line.index(line.startIndex, offsetBy: line.prefix(while: { $0 == " " }).count)
        var text = String(line[..<bracket])
        text.append("\\")
        text.append(contentsOf: line[bracket...])
        text.append("  ")
        return text
    }

    /// 定义行的标签。顶格写或最多缩进三格才算，所以缩进代码块里的不算。
    private static func definitionLabel(_ line: Substring) -> String? {
        let leading = line.prefix(while: { $0 == " " }).count
        guard leading <= 3 else { return nil }
        let content = line.dropFirst(leading)
        guard content.hasPrefix("[^"), let end = content.firstIndex(of: "]") else { return nil }
        let afterBracket = content[content.index(after: end)...].drop(while: { $0 == " " || $0 == "\t" })
        guard afterBracket.first == ":" else { return nil }
        return content[content.index(content.startIndex, offsetBy: 2)..<end].trimmingCharacters(in: .whitespaces)
    }

    // MARK: 围栏

    /// 一段围栏代码：记下开头的字符和长度，合上时要比它长
    private struct Fence {
        private let marker: Character
        private let length: Int

        /// 最多缩进三格的 ``` 或 ~~~ 开头。反引号围栏的信息串里不能再有反引号。
        init?(opening line: Substring) {
            let leading = line.prefix(while: { $0 == " " }).count
            guard leading <= 3, leading < line.count else { return nil }
            let content = line.dropFirst(leading)
            guard let marker = content.first, marker == "`" || marker == "~" else { return nil }
            let run = content.prefix(while: { $0 == marker }).count
            guard run >= 3, marker == "~" || !content.dropFirst(run).contains("`") else { return nil }
            self.marker = marker
            self.length = run
        }

        func closes(_ line: Substring) -> Bool {
            let leading = line.prefix(while: { $0 == " " }).count
            guard leading <= 3 else { return false }
            let content = line.dropFirst(leading)
            let run = content.prefix(while: { $0 == marker }).count
            return run >= length && content.dropFirst(run).allSatisfy { $0 == " " }
        }
    }
}
