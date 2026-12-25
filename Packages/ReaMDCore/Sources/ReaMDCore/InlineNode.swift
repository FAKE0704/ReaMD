import Foundation

/// 行内内容。
///
/// 两样东西在解析时已经处理掉，界面不用再管：
/// - 软换行。源文件里段落内的普通换行，两侧都是中文时不留空格，其余留一个空格。
/// - 行内 HTML。标签去掉、内容保留；`<br>` 当硬换行。
public indirect enum InlineNode: Hashable, Sendable {
    case text(String)
    /// 硬换行：行尾两个空格或反斜杠
    case lineBreak
    case code(String)
    case emphasis([InlineNode])
    case strong([InlineNode])
    case strikethrough([InlineNode])
    /// `destination` 以 `#` 开头的是页内锚点，指向标题的 `id`
    case link(destination: String, children: [InlineNode])
    case image(source: String, alt: String)
    /// Obsidian 的双链：`[[笔记名]]`、`[[笔记名|显示文字]]`、`[[笔记名#标题]]`。
    /// `target` 是 `|` 前面的全部，原样保留：可含文件夹路径、`#标题`、`.md`，也可能是百分号编码的。
    /// `children` 是 `|` 后面的显示文字；没写就是空数组，由界面按目标推一个出来。
    case wikilink(target: String, children: [InlineNode])
    /// Obsidian 的嵌入：`![[图片.png]]`、`![[图片.png|300]]`、`![[另一篇笔记]]`、`![[笔记#标题]]`。
    /// `target` 同双链。`argument` 是 `|` 后面的尺寸等参数，没写、或写了但去掉首尾空白后是空的，就是 `nil`。
    case embed(target: String, argument: String?)
    /// 数学公式：`$…$` 是行内的，跟着文字排；`$$…$$` 独占一行、居中（见 `InlineRun`）。
    /// `latex` 是两个定界符之间的原文，去掉首尾空白。
    case math(latex: String, display: Bool)
}

/// 公式在纯文字里占的位子：界面把公式画成一张图嵌在文字里，图片在属性字符串里就占这一个字符。
/// 搜索、高亮数的是纯文字，两边占的一样多才对得上。
public let mathPlaceholder = "\u{FFFC}"

public extension InlineNode {
    /// 纯文本。图片给出 alt，硬换行是换行符，嵌入给出目标的名字；
    /// 双链给出显示文字，没写显示文字的就是目标：读者看到的就是它，搜索也按它找。
    /// 公式只占一个占位符（`mathPlaceholder`），里面写的什么搜不到。
    var plainText: String {
        switch self {
        case .text(let string): return string
        case .lineBreak: return "\n"
        case .code(let code): return code
        case .emphasis(let children), .strong(let children), .strikethrough(let children), .link(_, let children):
            return children.plainText
        case .image(_, let alt): return alt
        case .wikilink(let target, let children):
            return children.isEmpty ? target : children.plainText
        case .embed(let target, _): return Self.embedText(target)
        case .math: return mathPlaceholder
        }
    }

    /// 和 `plainText` 一样，只是公式照原文写出来：给只排得出纯文字的地方用（大纲、提示框的标题）。
    var readableText: String {
        switch self {
        case .emphasis(let children), .strong(let children), .strikethrough(let children), .link(_, let children):
            return children.readableText
        case .wikilink(_, let children) where !children.isEmpty:
            return children.readableText
        case .math(let latex, let display):
            return display ? "$$\(latex)$$" : "$\(latex)$"
        default:
            return plainText
        }
    }

    var containsImage: Bool {
        switch self {
        case .image, .embed: return true
        case .emphasis(let children), .strong(let children), .strikethrough(let children), .link(_, let children),
             .wikilink(_, let children):
            return children.containsImage
        case .text, .lineBreak, .code, .math: return false
        }
    }

    /// 嵌入目标的可读文字，图片显示不出来时给读者看的：路径最后一段去掉扩展名，后面照带 `#标题`。
    static func embedText(_ target: String) -> String {
        let parts = target.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
        let name = String(parts[0].split(separator: "/").last ?? "")
        // 开头的点不算扩展名，`.hidden` 整个是名字
        var stem = Substring(name)
        if let dot = name.lastIndex(of: "."), dot != name.startIndex { stem = name[..<dot] }
        return parts.count > 1 ? "\(stem)#\(parts[1])" : String(stem)
    }
}

public extension Array where Element == InlineNode {
    var plainText: String {
        map(\.plainText).joined()
    }

    var readableText: String {
        map(\.readableText).joined()
    }

    var containsImage: Bool {
        contains { $0.containsImage }
    }
}
