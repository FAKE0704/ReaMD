/// 段落、标题按排版的办法切出来的片段。
public enum InlineRun: Hashable, Sendable {
    /// 显示成文字的一段
    case text([InlineNode])
    case image(source: String, alt: String)
    case embed(target: String, argument: String?)
    /// 独占一行的公式 `$$…$$`
    case math(latex: String)
}

public extension Array where Element == InlineNode {
    /// 按顶层的图片、嵌入、独占一行的公式切开，按原顺序；它们不在文字片段里。
    /// 只有顶层的才切：套在强调、链接这些里面的图片留在文字片段里，和排版的办法一致；公式在里面时跟着文字排。
    /// 空的文字片段不出现：开头、连续两张图之间、结尾都不补空片段。
    var inlineRuns: [InlineRun] {
        var runs: [InlineRun] = []
        var text: [InlineNode] = []
        func flush() {
            guard !text.isEmpty else { return }
            runs.append(.text(text))
            text = []
        }
        for node in self {
            switch node {
            case .image(let source, let alt):
                flush()
                runs.append(.image(source: source, alt: alt))
            case .embed(let target, let argument):
                flush()
                runs.append(.embed(target: target, argument: argument))
            case .math(let latex, let display) where display:
                flush()
                runs.append(.math(latex: latex))
            default:
                text.append(node)
            }
        }
        flush()
        return runs
    }
}
