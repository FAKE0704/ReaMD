import MarkReaderCore

/// 阅读页解析笔记的入口。
enum ReaderParsing {
    /// 认出来的公式先问 `MathRenderer` 画不画得出来，画不下来的照原文当文字显示（见 `MarkdownParser.parse`）。
    static func parse(_ text: String) -> ParsedDocument {
        MarkdownParser.parse(text, rendersMath: MathRenderer.supports)
    }
}
