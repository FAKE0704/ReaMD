import Foundation

public enum MarkdownBlock: Hashable {
    case heading(level: Int, text: String)
    case paragraph(text: String)
    case code(language: String?, lines: [String])
    case quote(lines: [String])
    case listItem(marker: String, text: String)   // "- " / "1. " etc.
    case divider
    case image(url: String)
    case table(header: [String], rows: [[String]])
}

/// 极轻量块级解析：标题 / 段落 / 围栏代码 / 引用 / 列表 / 分隔线。
/// 行内格式（粗斜体、链接、行内代码）交给 AttributedString(markdown:) 渲染。
public enum MarkdownParser {
    public static func parse(_ source: String) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        let lines = source.components(separatedBy: "\n")
        var i = 0

        while i < lines.count {
            let line = lines[i]

            if line.trimmingCharacters(in: .whitespaces).isEmpty { i += 1; continue }

            // fenced code
            if line.hasPrefix("```") {
                let lang = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                var body: [String] = []
                i += 1
                while i < lines.count, !lines[i].hasPrefix("```") {
                    body.append(lines[i]); i += 1
                }
                i += 1 // skip closing fence
                blocks.append(.code(language: lang.isEmpty ? nil : lang, lines: body))
                continue
            }

            // heading
            if let m = headingLevel(of: line) {
                blocks.append(.heading(level: m, text: String(line.dropFirst(m + 1)).trimmingCharacters(in: .whitespaces)))
                i += 1
                continue
            }

            // divider
            if isDivider(line) {
                blocks.append(.divider); i += 1; continue
            }

            // image (standalone line)
            if let url = imageOnly(line) {
                blocks.append(.image(url: url)); i += 1; continue
            }

            // pipe table
            if line.hasPrefix("|"), i + 1 < lines.count, isTableSeparator(lines[i + 1]) {
                let header = parseTableRow(line)
                var rows: [[String]] = []
                i += 2
                while i < lines.count, lines[i].hasPrefix("|") {
                    rows.append(parseTableRow(lines[i])); i += 1
                }
                blocks.append(.table(header: header, rows: rows))
                continue
            }

            // quote
            if line.hasPrefix(">") {
                var body: [String] = []
                while i < lines.count, lines[i].hasPrefix(">") {
                    body.append(lines[i].dropFirst(1).trimmingCharacters(in: .whitespaces)); i += 1
                }
                blocks.append(.quote(lines: body))
                continue
            }

            // list item
            if let item = listItem(line) {
                blocks.append(item)
                i += 1
                continue
            }

            // paragraph: gather consecutive plain lines
            var body: [String] = [line]
            i += 1
            while i < lines.count, isPlainParagraphLine(lines[i]) {
                body.append(lines[i]); i += 1
            }
            blocks.append(.paragraph(text: body.joined(separator: "\n")))
        }
        return blocks
    }

    private static func headingLevel(of line: String) -> Int? {
        guard line.hasPrefix("#") else { return nil }
        let level = line.prefix(while: { $0 == "#" }).count
        return (1...6).contains(level) && line.count > level ? level : nil
    }

    private static func imageOnly(_ line: String) -> String? {
        // 整行就是 ![alt](url)
        guard let r = try? NSRegularExpression(pattern: "^!\\[[^\\]]*\\]\\((\\S+)\\)$") else { return nil }
        guard let m = r.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              let rng = Range(m.range(at: 1), in: line) else { return nil }
        return String(line[rng])
    }

    private static func isTableSeparator(_ line: String) -> Bool {
        let cells = parseTableRow(line)
        return !cells.isEmpty && cells.allSatisfy { $0.range(of: "^:?-{3,}:?$", options: .regularExpression) != nil }
    }

    private static func parseTableRow(_ line: String) -> [String] {
        var t = line
        if t.hasPrefix("|") { t.removeFirst() }
        if t.hasSuffix("|") { t.removeLast() }
        return t.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func isDivider(_ line: String) -> Bool {
        let s = line.trimmingCharacters(in: .whitespaces)
        return ["---", "***", "___"].contains { s == $0 || s == String(repeating: $0.first!, count: s.count) && s.count >= 3 && Set(s).count == 1 && "-*_".contains(s.first!) }
    }

    private static func listItem(_ line: String) -> MarkdownBlock? {
        for m in ["- ", "* ", "+ "] where line.hasPrefix(m) {
            return .listItem(marker: "•", text: String(line.dropFirst(2)))
        }
        if let r = line.first, r.isNumber, line.dropFirst(1).hasPrefix(". ") {
            return .listItem(marker: String(r) + ".", text: String(line.dropFirst(3)))
        }
        return nil
    }

    private static func isPlainParagraphLine(_ line: String) -> Bool {
        !line.isEmpty
        && headingLevel(of: line) == nil
        && !line.hasPrefix("```")
        && !line.hasPrefix(">")
        && listItem(line) == nil
        && !isDivider(line)
        && !line.hasPrefix("|")
        && imageOnly(line) == nil
    }
}
