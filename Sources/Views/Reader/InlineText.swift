import MarkReaderCore
import SwiftUI

/// `[InlineNode]` → `AttributedString`：字体、删除线、链接都在这里落成。
/// 软换行和行内 HTML 已由 Core 处理掉，这里不用管。
enum InlineText {
    static func attributed(_ nodes: [InlineNode], fontSize: CGFloat, weight: Font.Weight = .regular,
                           fonts: ReaderFontSet = .system, accent: Color, secondary: Color = .secondary,
                           wikilinks: @escaping (String) -> VaultIndex.Link? = { _ in nil },
                           markdownLinks: @escaping (String) -> VaultIndex.LinkTarget? = { _ in nil },
                           highlight: String? = nil, linkScope: String? = nil, mathColor: Color = .primary,
                           images: MathImageList) -> AttributedString {
        var out = AttributedString()
        for node in nodes {
            append(node, to: &out, fontSize: fontSize, fonts: fonts, accent: accent,
                   traits: Traits(weight: weight, secondary: secondary, wikilinks: wikilinks, markdownLinks: markdownLinks,
                                  scope: linkScope, mathColor: mathColor, images: images))
        }
        if let highlight { Self.highlight(&out, query: highlight, accent: accent) }
        return out
    }

    /// 行内公式排好的图，按出现的顺序；属性字符串里每张图占一个占位符。
    /// 一路传下去的样式是按值拷的，图放在引用类型里才收得回来。
    final class MathImageList {
        var items: [TypesetFormula] = []
    }

    /// 属性字符串里的占位符换成公式的图，拼成一个 `Text`。
    ///
    /// 这个 iOS 上 `Text` 不画属性字符串里的 `NSTextAttachment`：占着位、看不见（12-20 在 iOS 26.5 的模拟器上试过）。
    /// 能用的办法是文字一段一个 `Text`、公式一个 `Text(Image)`，拼起来。搜索的高亮先在整段上画完再切，位置不会错。
    ///
    /// `Text` 把图的下沿贴在文字的基线上，公式的基线却在离下沿 `baseline` 的地方，所以每张图往下挪 `baseline`，
    /// 公式的基线才和文字的基线重合。往下挪多少，行就在下面多长多少：原本全在公式上面的空当分到了上下两边，
    /// 公式落在这一行的正中，不会压到下一行。
    static func text(_ attributed: AttributedString, images: [TypesetFormula]) -> Text {
        guard !images.isEmpty else { return Text(attributed) }
        var pieces: [Text] = []
        var start = attributed.startIndex
        var index = attributed.startIndex
        var next = 0
        while index < attributed.endIndex {
            // 公式的图一张一张按顺序来；对不上数目的占位符当没有
            guard attributed.characters[index] == "\u{FFFC}", next < images.count else {
                index = attributed.index(afterCharacter: index)
                continue
            }
            if start < index { pieces.append(Text(AttributedString(attributed[start..<index]))) }
            pieces.append(Text(Image(uiImage: images[next].image)).baselineOffset(-images[next].baseline))
            next += 1
            index = attributed.index(afterCharacter: index)
            start = index
        }
        if start < attributed.endIndex {
            pieces.append(Text(AttributedString(attributed[start..<attributed.endIndex])))
        }
        return pieces.dropFirst().reduce(pieces.first ?? Text("")) { $0 + $1 }
    }

    /// 把 `query` 命中的地方衬上底色（文内搜索）。匹配和计数用的是 Core 的同一个函数，找出来的几处和「共 n 处」对得上。
    static func highlight(_ text: inout AttributedString, query: String, accent: Color) {
        let plain = String(text.characters)
        // 先在纯文本上找出每一处是第几个到第几个字符，再在属性字符串里一个字符一个字符地走过去
        let spans = TextSearch.ranges(of: query, in: plain).map {
            (plain.distance(from: plain.startIndex, to: $0.lowerBound), plain.distance(from: plain.startIndex, to: $0.upperBound))
        }
        guard !spans.isEmpty else { return }
        var cursor = text.startIndex
        var position = 0
        for (start, end) in spans {
            while position < start, cursor < text.endIndex {
                cursor = text.index(afterCharacter: cursor)
                position += 1
            }
            let from = cursor
            var to = cursor
            while position < end, to < text.endIndex {
                to = text.index(afterCharacter: to)
                position += 1
            }
            text[from..<to].backgroundColor = accent.opacity(0.22)
        }
    }

    /// 一路继承下来的样式：加粗、斜体、删除线、链接，以及置灰。
    private struct Traits {
        var weight: Font.Weight = .regular
        var italic = false
        var struck = false
        var link: URL? = nil
        /// 找不到目标的双链：用次要颜色，不能点
        var dimmed = false
        var secondary: Color = .secondary
        var wikilinks: (String) -> VaultIndex.Link? = { _ in nil }
        var markdownLinks: (String) -> VaultIndex.LinkTarget? = { _ in nil }
        /// 这几段文字在哪一块里（见 `ReaderStyle.linkScope`）；库里的笔记链接的地址里带上它
        var scope: String? = nil
        /// 行内公式的颜色：公式是画成图嵌进来的，不跟着文字的颜色走，得单独给
        var mathColor: Color = .primary
        var images: MathImageList

        func with<Value>(_ keyPath: WritableKeyPath<Self, Value>, _ value: Value) -> Self {
            var copy = self
            copy[keyPath: keyPath] = value
            return copy
        }
    }

    private static func append(_ node: InlineNode, to out: inout AttributedString,
                               fontSize: CGFloat, fonts: ReaderFontSet, accent: Color, traits: Traits) {
        switch node {
        case .text(let string):
            // 链接里的文字不再二次识别裸网址
            if traits.link == nil, !traits.dimmed, let pieces = linkify(string) {
                for piece in pieces {
                    append(piece, to: &out, fontSize: fontSize, fonts: fonts, accent: accent, traits: traits)
                }
            } else {
                out += run(string, fontSize: fontSize, fonts: fonts, accent: accent, traits: traits)
            }
        case .lineBreak:
            out += run("\n", fontSize: fontSize, fonts: fonts, accent: accent, traits: traits)
        case .code(let code):
            out += run(code, fontSize: fontSize - 1, fonts: fonts, accent: accent, traits: traits, mono: true)
        case .emphasis(let children):
            for child in children {
                append(child, to: &out, fontSize: fontSize, fonts: fonts, accent: accent,
                       traits: traits.with(\.italic, true))
            }
        case .strong(let children):
            for child in children {
                append(child, to: &out, fontSize: fontSize, fonts: fonts, accent: accent,
                       traits: traits.with(\.weight, .bold))
            }
        case .strikethrough(let children):
            for child in children {
                append(child, to: &out, fontSize: fontSize, fonts: fonts, accent: accent,
                       traits: traits.with(\.struck, true))
            }
        case .link(let destination, let children):
            // `[文字](笔记.md)` 这种 Markdown 写法的链接指到库里的笔记时和双链一样：目标原样放进链接，点的时候再去找。
            // 网页、页内锚点、库里的附件照旧带着原来的地址；库里没有的置灰
            switch traits.markdownLinks(destination) {
            case .missing:
                unresolved(children, to: &out, fontSize: fontSize, fonts: fonts, accent: accent, traits: traits)
            case .note:
                write(children, to: &out, fontSize: fontSize, fonts: fonts, accent: accent,
                      traits: traits.with(\.link, noteLink(destination, scope: traits.scope, after: out)))
            case .attachment, .elsewhere, .none:
                // 目标拼不成 URL 的，当普通文字
                write(children, to: &out, fontSize: fontSize, fonts: fonts, accent: accent,
                      traits: URL(string: destination).map { traits.with(\.link, $0) } ?? traits)
            }
        case .wikilink(let target, let children):
            wikilink(target: target, children: children, to: &out, fontSize: fontSize, fonts: fonts,
                     accent: accent, traits: traits)
        case .image(_, let alt):
            // 图片在段落里单独排版；出现在标题、表格等位置时显示 alt
            out += run(alt, fontSize: fontSize, fonts: fonts, accent: accent, traits: traits)
        case .embed(let target, _):
            // 嵌入在段落里展开；出现在标题、表格等位置时只显示名字
            out += run(InlineNode.embedText(target), fontSize: fontSize, fonts: fonts, accent: accent, traits: traits)
        case .math(let latex, false):
            // 行内公式是画成图嵌进来的，跟着文字换行；画不出来（不该发生，解析时问过了）就照原文
            if let image = MathRenderer.inline(latex, fontSize: fontSize, color: UIColor(traits.mathColor)) {
                traits.images.items.append(image)
                out += AttributedString("\u{FFFC}")
            } else {
                out += run("$\(latex)$", fontSize: fontSize, fonts: fonts, accent: accent, traits: traits)
            }
        case .math(let latex, _):
            // 套在粗体、链接里的 `$$…$$` 跟着文字排，这儿只显示得出原文
            out += run("$$\(latex)$$", fontSize: fontSize, fonts: fonts, accent: accent, traits: traits)
        }
    }

    /// 双链：库里找得到目标就是可以点的链接，找不到就置灰、不能点。
    /// 没写显示文字的，照目标显示。
    private static func wikilink(target: String, children: [InlineNode], to out: inout AttributedString,
                                 fontSize: CGFloat, fonts: ReaderFontSet, accent: Color, traits: Traits) {
        let link = traits.wikilinks(target)
        let label: [InlineNode] = children.isEmpty ? [.text(link?.label ?? WikiTarget(target).label)] : children
        if link != nil {
            write(label, to: &out, fontSize: fontSize, fonts: fonts, accent: accent,
                  traits: traits.with(\.link, noteLink(target, scope: traits.scope, after: out)))
        } else {
            unresolved(label, to: &out, fontSize: fontSize, fonts: fonts, accent: accent, traits: traits)
        }
    }

    /// 找不到目标的链接：用次要颜色，不能点；和找得到的链接只靠颜色区分（创始人 12-21：不再标「未找到」）
    private static func unresolved(_ nodes: [InlineNode], to out: inout AttributedString,
                                   fontSize: CGFloat, fonts: ReaderFontSet, accent: Color, traits: Traits) {
        write(nodes, to: &out, fontSize: fontSize, fonts: fonts, accent: accent, traits: traits.with(\.dimmed, true))
    }

    /// 这几个节点都用同一种样式写下
    private static func write(_ nodes: [InlineNode], to out: inout AttributedString,
                              fontSize: CGFloat, fonts: ReaderFontSet, accent: Color, traits: Traits) {
        for node in nodes {
            append(node, to: &out, fontSize: fontSize, fonts: fonts, accent: accent, traits: traits)
        }
    }

    /// 双链的目标放进 URL 的查询项里，原样带过去：目标里有 `/`、`#`、`%` 这些字符，放路径里会被改写
    static func wikiURL(_ target: String, occurrence: String? = nil) -> URL {
        var parts = URLComponents()
        parts.scheme = "reamd"
        parts.host = "wiki"
        parts.queryItems = [URLQueryItem(name: "target", value: target)]
        if let occurrence { parts.queryItems?.append(URLQueryItem(name: "at", value: occurrence)) }
        return parts.url!
    }

    /// 库里的笔记链接的地址，除了目标还带上它在哪一块、从这一块文字的第几个字符开始。
    /// 同一篇里指向同一篇笔记的链接可以有好几个，预览要靠这个分清再点的是不是刚才那个（见 `ReaderView.follow`）
    private static func noteLink(_ target: String, scope: String?, after out: AttributedString) -> URL {
        wikiURL(target, occurrence: scope.map { "\($0)@\(out.characters.count)" })
    }

    /// `wikiURL` 带过来的目标
    static func wikiTarget(of url: URL) -> String? {
        part("target", of: url)
    }

    /// `wikiURL` 带过来的「哪一块、第几个字符」；没带是 nil
    static func wikiOccurrence(of url: URL) -> String? {
        part("at", of: url)
    }

    /// 从这种地址里取一个查询项；不是这种地址返回 nil
    private static func part(_ name: String, of url: URL) -> String? {
        guard url.scheme == "reamd", url.host == "wiki",
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        return parts.queryItems?.first { $0.name == name }?.value
    }

    /// 一段纯文字落成属性字符串。按「中文/其它」分段各配各的字体（见 `ReaderFontSet.segments`）；
    /// `mono` 是行内代码，整段等宽、不分段（中文代码字自然落到系统回退）。
    private static func run(_ string: String, fontSize: CGFloat, fonts: ReaderFontSet,
                            accent: Color, traits: Traits, mono: Bool = false) -> AttributedString {
        var out = AttributedString()
        let segments = mono ? [(string, false)] : ReaderFontSet.segments(of: string)
        for segment in segments {
            var piece = AttributedString(segment.text)
            piece.font = mono
                ? Font.system(size: fontSize, weight: traits.weight, design: .monospaced)
                : fonts.font(cjk: segment.cjk, size: fontSize, weight: traits.weight, italic: traits.italic && !segment.cjk)
            if traits.struck { piece.strikethroughStyle = NSUnderlineStyle.single }
            if traits.dimmed {
                piece.foregroundColor = traits.secondary
            } else if let link = traits.link {
                piece.link = link
                piece.foregroundColor = accent
            }
            out += piece
        }
        return out
    }

    // MARK: - 裸网址

    private static let linkDetector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    /// 把一段纯文本里的 http(s) 裸网址拆成「文字 / 链接」片段；没有网址返回 nil。
    static func linkify(_ string: String) -> [InlineNode]? {
        guard let detector = linkDetector else { return nil }
        let matches = detector.matches(in: string, options: [], range: NSRange(string.startIndex..., in: string))
        var pieces: [InlineNode] = []
        var cursor = string.startIndex
        for match in matches {
            guard let range = Range(match.range, in: string), let url = match.url,
                  url.scheme == "http" || url.scheme == "https" else { continue }
            if range.lowerBound > cursor {
                pieces.append(.text(String(string[cursor..<range.lowerBound])))
            }
            pieces.append(.link(destination: url.absoluteString, children: [.text(String(string[range]))]))
            cursor = range.upperBound
        }
        guard !pieces.isEmpty else { return nil }
        if cursor < string.endIndex {
            pieces.append(.text(String(string[cursor..<string.endIndex])))
        }
        return pieces
    }
}
