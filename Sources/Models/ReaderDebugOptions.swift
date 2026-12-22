#if DEBUG
import Foundation
import MarkReaderCore

/// 调试用的启动参数，方便脚本化截图（`xcrun simctl launch` 后面直接跟参数）：
/// - `-reamd.fixture <name>`：不经过书库，直接打开内置样稿
/// - `-reamd.file <path>`：同上，打开磁盘上的一份文档
/// - `-reamd.vault <path>`：启动时把磁盘上的一个文件夹当库打开（见 `VaultStore`），书库首页列的就是它
/// - `-reamd.note <笔记>`：和 `-reamd.vault` 一起用，库一打开就进这一篇（相对库根目录的路径，或文件名）
/// - `-reamd.chrome hidden`：阅读页一打开就在沉浸阅读的状态，导航栏、状态栏和底部工具条都收起
/// - `-reamd.scrollTo <n|a.b.c|#锚点>`：打开后滚到第 n 个顶层块、某个块路径或某个标题
/// - `-reamd.show <outline|search>`：打开后弹出大纲或搜索抽屉，`-reamd.search <text>` 预填搜索词
/// - `-reamd.vault <库目录> -reamd.mathReport <输出文件>`：启动后把库里的公式都问一遍排版引擎，数目写进文件（`MathCoverage`）
/// - `-reamd.open <path>`：当作别的 app 送进来的文件，走和「用 ReaMD 打开」同一段处理代码；可以写多个（界面测试用）
/// - `-reamd.forget <文档名>`：启动时把书库里同名的文档移除；可以写多个（界面测试收尾用）
///
/// 主题和字号走 AppStorage 的参数域，不用另外写代码：`-reader.theme night`、`-reader.fontSize 20`、`-reader.font songti`（字体 id 见 `ReaderFontSet.catalog`）。
struct ReaderDebugOptions {
    let arguments: [String]

    init(_ arguments: [String] = ProcessInfo.processInfo.arguments) {
        self.arguments = arguments
    }

    /// `-reamd.fixture <name>` 或 `-reamd.file <path>` 指定的样稿
    var fixture: FixtureDocument? {
        value("reamd.fixture").flatMap(FixtureDocument.named)
            ?? value("reamd.file").flatMap(FixtureDocument.open)
    }
    var vault: String? { value("reamd.vault") }
    var opens: [String] { values("reamd.open") }
    var forgets: [String] { values("reamd.forget") }
    var openNote: String? { value("reamd.note") }
    /// 写了 `-reamd.chrome hidden` 时为真
    var hidesChrome: Bool { value("reamd.chrome") == "hidden" }
    var scrollTo: String? { value("reamd.scrollTo") }
    var showSheet: String? { value("reamd.show") }
    var searchText: String? { value("reamd.search") }
    var mathReport: String? { value("reamd.mathReport") }

    /// `-reamd.scrollTo` 对应的块路径：`#锚点` 用大纲解析，`a.b.c` 是块路径，`n` 是顶层块下标
    func scrollPath(in parsed: ParsedDocument) -> [Int]? {
        guard let target = scrollTo else { return nil }
        if target.hasPrefix("#") { return parsed.resolveAnchor(target)?.path }
        let path = target.split(separator: ".").compactMap { Int($0) }
        guard !path.isEmpty, parsed.contains(path: path) else { return nil }
        return path
    }

    /// 取 `-key value` 或 `-key=value` 里 key 对应的值（写了多个时是第一个）
    private func value(_ key: String) -> String? {
        values(key).first
    }

    /// `-key value` 或 `-key=value` 里 key 对应的所有的值，按写的先后
    private func values(_ key: String) -> [String] {
        var found: [String] = []
        for (index, argument) in arguments.enumerated() {
            if argument == "-\(key)" {
                if index + 1 < arguments.count { found.append(arguments[index + 1]) }
            } else if argument.hasPrefix("-\(key)=") {
                found.append(String(argument.dropFirst(key.count + 2)))
            }
        }
        return found
    }
}
#endif
