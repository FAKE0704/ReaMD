import Foundation
import Markdown

/// 解析入口：把 Markdown 源文件变成 `ParsedDocument`。遵循 CommonMark + GFM，外加 Obsidian 的双链、嵌入、提示框和数学公式。
public enum MarkdownParser {
    /// - Parameter rendersMath: 认出来的公式先问它画不画得出来，画不下来的照原文当文字显示。不问就都当成公式。
    public static func parse(_ source: String, rendersMath: ((String) -> Bool)? = nil) -> ParsedDocument {
        let text = SourceText.normalize(source)
        let (frontMatter, body, lineOffset) = FrontMatter.split(text)
        // 脚注的定义行先改成普通文字，免得被解析引擎吃掉（见 FootnoteEscaper）
        let escaped = FootnoteEscaper.escape(body)
        // 智能标点关掉：直引号、破折号照原文显示，不替读者改成弯的
        let document = Document(parsing: escaped.text, options: [.disableSmartOpts])

        var converter = BlockConverter(escaped: escaped, lineOffset: lineOffset, rendersMath: rendersMath)
        var blocks: [MarkdownBlock] = []
        for child in document.children {
            if let block = converter.convert(child, path: [blocks.count]) { blocks.append(block) }
        }
        HeadingIDs.assign(&blocks)

        return ParsedDocument(
            metadata: FrontMatter.metadata(frontMatter),
            blocks: blocks,
            spans: converter.spans)
    }
}
