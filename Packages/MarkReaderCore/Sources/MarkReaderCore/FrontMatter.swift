import Foundation

/// 开头的信息头：`---` 包起来的一段 YAML。规范里没有它，CommonMark 会把第一行当成分割线、
/// 中间的内容当成标题或段落，所以要先切出去。
enum FrontMatter {
    /// - Returns: 信息头原文（没有就是 `nil`）、正文、正文第一行的前一行在源文件里的行号
    static func split(_ text: String) -> (raw: String?, body: String, lineOffset: Int) {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        guard lines.count > 1, isDelimiter(lines[0]),
              let end = lines.indices.dropFirst().first(where: { isDelimiter(lines[$0]) }),
              looksLikeYAML(lines[1..<end]) else {
            return (nil, text, 0)
        }
        return (lines[1..<end].joined(separator: "\n"), lines[(end + 1)...].joined(separator: "\n"), end + 1)
    }

    /// 信息头里的几样：标题、标签、别名。没有信息头就是空的。
    static func metadata(_ frontMatter: String?) -> DocumentMetadata {
        guard let frontMatter else { return .empty }
        return DocumentMetadata(
            title: title(in: frontMatter),
            tags: tags(in: frontMatter),
            aliases: aliases(in: frontMatter),
            frontMatter: frontMatter)
    }

    /// 信息头里的 `title`。只认简单的单行写法：引号去掉，块标量、锚点这类取不了。
    static func title(in frontMatter: String) -> String? {
        for line in frontMatter.split(separator: "\n", omittingEmptySubsequences: false) {
            if let entry = mapping(line), entry.key == "title", let value = scalar(entry.value) { return value }
        }
        return nil
    }

    /// 信息头里 `tags` 的每一项，开头的 `#` 去掉。写法见 `list(in:keys:strip:)`。
    static func tags(in frontMatter: String) -> [String] {
        list(in: frontMatter, keys: ["tags", "tag"], strip: "#")
    }

    /// 信息头里 `aliases` 的每一项。写法见 `list(in:keys:strip:)`。
    static func aliases(in frontMatter: String) -> [String] {
        list(in: frontMatter, keys: ["aliases", "alias"], strip: nil)
    }

    /// 信息头里的列表型字段。`keys` 按优先级排列（`tags` 在 `tag` 之前），哪个先找到就用哪个。
    /// 只认这几个键用得上的写法：
    /// - 同一行的流式序列 `key: [a, b]`，括号没闭合就接着拼下面的缩进行；嵌套的序列拍平。
    /// - 下一行起的块序列，`- a` 每行一项，缩进与否都行，里面再写 `[a, b]` 也拍平。
    /// - 单个标量 `key: a`。
    /// 每一项去掉首尾空白和引号、行尾注释；`strip` 给了就把开头的那个字符去掉，但后面紧跟空格的算注释。
    /// 锚点、块标量这类取不了，当作没有：解析不了的返回空数组，不抛错。
    static func list(in frontMatter: String, keys: [String], strip: Character?) -> [String] {
        let lines = frontMatter.split(separator: "\n", omittingEmptySubsequences: false)
        var found: (value: String, following: ArraySlice<Substring>)?
        for key in keys {
            if let index = lines.indices.first(where: { mapping(lines[$0])?.key == key }) {
                found = (mapping(lines[index])?.value ?? "", lines[(index + 1)...])
                break
            }
        }
        guard let found else { return [] }
        let raw: [String]
        if found.value.isEmpty {
            raw = blockItems(found.following)
        } else if found.value.hasPrefix("[") {
            guard let items = flow(found.value, continuedBy: found.following) else { return [] }
            raw = items
        } else {
            raw = [found.value]
        }
        return items(raw, strip: strip)
    }

    /// 块序列：键的下一行起，每行一项 `- a`，缩进不缩进都行，`- - a` 再嵌一层的拍平；遇到别的内容为止。
    private static func blockItems(_ lines: ArraySlice<Substring>) -> [String] {
        var items: [String] = []
        for line in lines {
            var text = line.trimmingCharacters(in: .whitespaces)
            var isItem = false
            while text.hasPrefix("- ") {
                text = text.dropFirst(2).trimmingCharacters(in: .whitespaces)
                isItem = true
            }
            guard isItem else { break }
            items.append(String(text))
        }
        return items
    }

    /// 一行开头的流式序列 `[a, b]`，括号没闭合就接着拼上后面的缩进行，还闭合不了返回 `nil`。给出各项原文。
    private static func flow(_ text: String, continuedBy lines: ArraySlice<Substring>) -> [String]? {
        var text = text
        var rest = lines.prefix(while: { $0.hasPrefix(" ") || $0.hasPrefix("\t") })
        while true {
            if let items = flowItems(text) { return items }
            guard !rest.isEmpty else { return nil }
            text += "\n" + String(rest.removeFirst())
        }
    }

    /// 逐个字符读一个流式序列。引号里的逗号、方括号不算数；序列可以嵌套，里面的方括号留在项的原文里，由上层拍平。
    /// 括号没闭合返回 `nil`。
    private static func flowItems(_ text: String) -> [String]? {
        guard text.hasPrefix("[") else { return nil }
        let characters = Array(text)
        var items: [String] = []
        var current = ""
        var quote: Character?
        var depth = 0
        var i = 0
        while i < characters.count {
            let character = characters[i]
            if let mark = quote {
                current.append(character)
                if character == mark {
                    // 单引号里的 `''` 是一个引号
                    if mark == "'", i + 1 < characters.count, characters[i + 1] == "'" {
                        current.append("'")
                        i += 1
                    } else {
                        quote = nil
                    }
                }
            } else if character == "\"" || character == "'" {
                quote = character
                current.append(character)
            } else if character == "[", depth > 0 {
                depth += 1
                current.append(character)
            } else if character == "[" {
                depth += 1
            } else if character == "]", depth > 1 {
                depth -= 1
                current.append(character)
            } else if character == "]" {
                // 括号可能跨了行，换行也一起去掉
                items.append(current.trimmingCharacters(in: .whitespacesAndNewlines))
                return items
            } else if character == ",", depth == 1 {
                items.append(current.trimmingCharacters(in: .whitespacesAndNewlines))
                current = ""
            } else {
                current.append(character)
            }
            i += 1
        }
        return nil
    }

    /// 序列里的一项收拾干净：开头是 `[` 的是嵌套的序列，拍平再算；其余去引号、去行尾注释，空的不要。
    private static func items(_ raw: [String], strip: Character?) -> [String] {
        raw.flatMap { text in
            text.hasPrefix("[") ? items(flowItems(text) ?? [], strip: strip) : [item(text, strip: strip)].compactMap { $0 }
        }
    }

    /// 一项的原文。`strip` 给了就先看开头的那个字符：`#a` 的 `#` 去掉，`# 注释` 是注释，算空的。
    private static func item(_ raw: String, strip: Character?) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let strip, text.first == strip, text.dropFirst().first != " " { text = String(text.dropFirst()) }
        let value = text.first == "\"" || text.first == "'" ? unquote(text) : scalar(text)
        guard let value, let strip, value.first == strip else { return value }
        return unquote(String(value.dropFirst()))
    }

    private static func isDelimiter(_ line: Substring) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed == "---" || trimmed == "..."
    }

    /// 里面至少有一行顶层的 `键: 值`，且没缩进的每一行都像 YAML。这样以分割线开头的普通文章不会被误认。
    private static func looksLikeYAML(_ lines: ArraySlice<Substring>) -> Bool {
        let top = lines.filter { !$0.hasPrefix(" ") && !$0.hasPrefix("\t") }
        guard top.contains(where: { mapping($0) != nil }) else { return false }
        return top.allSatisfy { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return trimmed.isEmpty || trimmed.hasPrefix("#") || trimmed.hasPrefix("- ") || mapping(line) != nil
        }
    }

    /// 顶层的一行 `键: 值`。
    private static func mapping(_ line: Substring) -> (key: String, value: String)? {
        guard !line.hasPrefix(" "), !line.hasPrefix("\t"), let colon = line.firstIndex(of: ":") else { return nil }
        let key = line[..<colon].trimmingCharacters(in: .whitespaces)
        guard key.first.map({ $0.isLetter || $0 == "_" }) == true,
              key.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" || $0 == "." }) else { return nil }
        return (key, line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces))
    }

    /// 把标量的字面量收拾干净；取不了就返回 `nil`。
    private static func scalar(_ raw: String) -> String? {
        var value = raw
        if let comment = value.range(of: " #") { value = String(value[..<comment.lowerBound]) }
        value = value.trimmingCharacters(in: .whitespaces)
        guard let first = value.first, !"&*|>[{#".contains(first) else { return nil }
        return unquote(value)
    }

    /// 去掉首尾空白和成对的引号，单引号里的 `''` 是一个引号；空了就是 `nil`。
    private static func unquote(_ raw: String) -> String? {
        var value = raw.trimmingCharacters(in: .whitespaces)
        for quote in ["\"", "'"] where value.hasPrefix(quote) && value.hasSuffix(quote) && value.count >= 2 {
            value = String(value.dropFirst().dropLast())
            if quote == "'" { value = value.replacingOccurrences(of: "''", with: "'") }
        }
        return value.isEmpty ? nil : value
    }
}
