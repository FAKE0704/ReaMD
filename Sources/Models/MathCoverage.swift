#if DEBUG
import Foundation
import MarkReaderCore
import SwiftUI
import UIKit

/// 调试用：把一个库里的笔记都解析一遍，认出来的公式逐个问排版引擎画不画得出来，把数目写到文件里。
/// 启动参数 `-reamd.vault <库目录> -reamd.mathReport <输出文件>`（见 `ReaderDebugOptions`）；
/// 平时不用手敲，`scripts/math-coverage.sh <库目录>` 一条命令跑。
/// 报告里只有数目、报错信息和 LaTeX 里的命令名，不写笔记的内容。
enum MathCoverage {
    /// 一条公式；`display` 说明它是不是独占一行的
    struct Formula: Sendable {
        let latex: String
        let display: Bool
    }

    /// 一个库里认出来的公式，和每条画不画得出来
    struct Checked: Sendable {
        var notes = 0
        var formulas: [Formula] = []
        var drawn: [String] = []
        var failures: [(latex: String, message: String)] = []
    }

    /// 启动参数里要求写报告就写
    static func writeReportIfRequested() async {
        let debug = ReaderDebugOptions()
        guard let output = debug.mathReport, let vault = debug.vault else { return }
        // 解析和校验费时，放到后台线程；出图要碰 UIKit，留在主线程上（见 `report`）
        let checked = await Task.detached(priority: .utility) { check(URL(fileURLWithPath: vault)) }.value
        let text = report(checked)
        try? text.write(toFile: output, atomically: true, encoding: .utf8)
    }

    /// 把库里的笔记都解析一遍，认出来的公式逐个问排版引擎画不画得出来
    static func check(_ vault: URL) -> Checked {
        var checked = Checked()
        for file in markdownFiles(in: vault) {
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
            checked.notes += 1
            checked.formulas += MarkdownParser.parse(text).blocks.flatMap { math(in: $0) }
        }
        // 和读的时候问的是同一个入口：Obsidian 认、SwiftMath 不认的写法先换成等价的（见 `MathRenderer.compatible`）
        for formula in checked.formulas {
            if let message = MathRenderer.failure(of: formula.latex) {
                checked.failures.append((formula.latex, message.components(separatedBy: " ").prefix(4).joined(separator: " ")))
            } else {
                checked.drawn.append(formula.latex)
            }
        }
        return checked
    }

    /// 报告的正文。在主线程上调：出图的时候 UIKit 的视图只能在主线程上建
    static func report(_ checked: Checked) -> String {
        let formulas = checked.formulas
        let failures = checked.failures
        var lines = [
            "笔记 \(checked.notes) 篇",
            "公式 \(formulas.count) 个：行内 \(formulas.filter { !$0.display }.count)，独占一行 \(formulas.filter(\.display).count)",
            "画得出来 \(checked.drawn.count) 个，画不出来 \(failures.count) 个（\(percent(failures.count, of: formulas.count))%）",
            cacheHits(checked.drawn),
        ]
        lines += tally(failures.map(\.message), 15, title: "画不出来的，按报错")
        // 只在画不出来的公式里出现、画得出来的公式里一次都没出现过的命令，多半就是引擎不认的那些
        let supported = Set(checked.drawn.flatMap(commands))
        let missing = failures.flatMap { commands($0.latex).filter { !supported.contains($0) } }
        lines += tally(missing, 50, title: "只在画不出来的公式里出现的命令")
        lines += tally(failures.map { shape($0.latex) }, 30, title: "画不出来的公式长什么样（字母 a、数字 9、汉字 中）")
        return lines.joined(separator: "\n") + "\n"
    }

    /// 排好的图有缓存：同一个公式紧接着再要一遍，拿到的该是同一张图。数一数第二遍拿到的还是第一遍那张的有多少。
    /// 固定颜色（纸张这些主题的正文色）和动态颜色（经典主题的正文色 `.primary`）各数一遍；颜色每次都新造一个，和界面上一样。
    private static func cacheHits(_ drawn: [String]) -> String {
        func hits(_ color: () -> UIColor) -> Int {
            drawn.indices.filter { index in
                let latex = drawn[index]
                guard let first = MathRenderer.inline(latex, fontSize: 17, color: color()) else { return false }
                return first === MathRenderer.inline(latex, fontSize: 17, color: color())
            }.count
        }
        let fixed = hits { UIColor(red: 0.15, green: 0.14, blue: 0.12, alpha: 1) }
        let dynamic = hits { UIColor(Color.primary) }
        return "缓存的命中（同一公式紧接着再要一遍，拿到同一张图）：固定颜色 \(fixed)/\(drawn.count)，动态颜色 \(dynamic)/\(drawn.count)"
    }

    /// 库里的 Markdown 文件，不看 `.obsidian`、`.trash`、`.git`
    private static func markdownFiles(in vault: URL) -> [URL] {
        var files: [URL] = []
        let walker = FileManager.default.enumerator(at: vault, includingPropertiesForKeys: nil)
        while let element = walker?.nextObject() as? URL {
            let name = element.lastPathComponent
            if [".obsidian", ".trash", ".git"].contains(name) {
                walker?.skipDescendants()
                continue
            }
            if element.pathExtension.lowercased() == "md" { files.append(element) }
        }
        return files
    }

    private static func math(in inlines: [InlineNode]) -> [Formula] {
        inlines.flatMap { node in
            switch node {
            case .math(let latex, let display): return [Formula(latex: latex, display: display)]
            case .emphasis(let c), .strong(let c), .strikethrough(let c), .link(_, let c), .wikilink(_, let c): return math(in: c)
            default: return []
            }
        }
    }

    private static func math(in block: MarkdownBlock) -> [Formula] {
        switch block {
        case .heading(_, _, let i), .paragraph(let i): return math(in: i)
        case .quote(let c): return c.flatMap { math(in: $0) }
        case .callout(let c): return c.children.flatMap { math(in: $0) }
        case .list(_, _, let items): return items.flatMap { $0.blocks.flatMap { math(in: $0) } }
        case .table(let t): return (t.head + t.body.flatMap { $0 }).flatMap { math(in: $0) }
        case .code, .divider, .html: return []
        }
    }

    /// LaTeX 里的命令和环境，如 `\frac`、`\begin{align}`
    private static func commands(_ latex: String) -> [String] {
        var out: [String] = []
        var rest = latex[...]
        while let range = rest.range(of: #"\\(begin\{[a-zA-Z*]+\}|[a-zA-Z]+)"#, options: .regularExpression) {
            out.append(String(rest[range]))
            rest = rest[range.upperBound...]
        }
        return out
    }

    /// 样子：字母写成 a、汉字写成 中、数字写成 9，只留结构，最长 60 个字符
    private static func shape(_ latex: String) -> String {
        var text = String(latex.map { c in
            if c.unicodeScalars.contains(where: { (0x4E00...0x9FFF).contains($0.value) }) { return "中" }
            if c.isLetter { return "a" }
            if c.isNumber { return "9" }
            return c
        })
        if text.count > 60 { text = String(text.prefix(60)) + "…" }
        return text
    }

    private static func percent(_ part: Int, of total: Int) -> String {
        String(format: "%.1f", Double(part) / Double(max(total, 1)) * 100)
    }

    /// 数一数，多的在前；一样多时按名字排
    private static func tally(_ items: [String], _ limit: Int, title: String) -> [String] {
        var counts: [String: Int] = [:]
        items.forEach { counts[$0, default: 0] += 1 }
        let top = counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(limit)
        return ["", "■ \(title)"] + top.map { "   \($0.value)\t\($0.key)" }
    }
}
#endif
