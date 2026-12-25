import Foundation

/// 给标题生成页内锚点，做法和 GitHub 一致：转小写，去掉字母、数字、空格、连字符、下划线以外的字符，
/// 空格换成连字符；重复的依次加 `-1`、`-2`。汉字保留。
struct HeadingSlugger {
    private var used: Set<String> = []

    mutating func id(for heading: String) -> String {
        let base = Self.slug(heading)
        var candidate = base
        var n = 0
        while used.contains(candidate) {
            n += 1
            candidate = "\(base)-\(n)"
        }
        used.insert(candidate)
        return candidate
    }

    static func slug(_ heading: String) -> String {
        let kept = heading.lowercased().filter { character in
            character == " " || character == "-" || character == "_"
                || character.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) }
        }
        let slug = kept.replacingOccurrences(of: " ", with: "-").trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return slug.isEmpty ? "heading" : slug
    }
}

/// 按文档顺序给每个标题填上锚点，嵌套在引用、提示框和列表里的标题也算。
enum HeadingIDs {
    static func assign(_ blocks: inout [MarkdownBlock]) {
        var slugger = HeadingSlugger()
        assign(&blocks, with: &slugger)
    }

    private static func assign(_ blocks: inout [MarkdownBlock], with slugger: inout HeadingSlugger) {
        for i in blocks.indices {
            switch blocks[i] {
            // 公式按原文算：锚点和公式没被认出来时的一样
            case .heading(let level, _, let inlines):
                blocks[i] = .heading(level: level, id: slugger.id(for: inlines.readableText), inlines: inlines)
            case .quote(var children):
                assign(&children, with: &slugger)
                blocks[i] = .quote(children)
            case .callout(let callout):
                var children = callout.children
                assign(&children, with: &slugger)
                blocks[i] = .callout(MarkdownCallout(
                    type: callout.type, title: callout.title, folding: callout.folding, children: children))
            case .list(let kind, let tight, var items):
                for k in items.indices { assign(&items[k].blocks, with: &slugger) }
                blocks[i] = .list(kind, tight: tight, items: items)
            case .paragraph, .code, .table, .divider, .html:
                break
            }
        }
    }
}
