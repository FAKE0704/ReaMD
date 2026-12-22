import Foundation

/// 原始 HTML 的几条取舍。这个阅读器不渲染 HTML。
enum HTMLText {
    /// `<br>`、`<br/>`、`<BR />` 这类换行标签。
    static func isLineBreak(_ tag: String) -> Bool {
        let name = tag.lowercased().filter { !$0.isWhitespace }
        return name == "<br>" || name == "<br/>"
    }

    /// 整块 HTML 要不要藏起来：脚本、样式，以及只剩注释的块。
    static func isHiddenBlock(_ html: String) -> Bool {
        let lowered = html.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lowered.hasPrefix("<script") || lowered.hasPrefix("<style") { return true }
        return removingComments(lowered).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func removingComments(_ html: String) -> String {
        var out = ""
        var rest = html[...]
        while let open = rest.range(of: "<!--") {
            out.append(contentsOf: rest[..<open.lowerBound])
            guard let close = rest[open.upperBound...].range(of: "-->") else { return out }
            rest = rest[close.upperBound...]
        }
        out.append(contentsOf: rest)
        return out
    }
}
