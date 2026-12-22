import Foundation
import Observation
import UniformTypeIdentifiers

/// 别的 app 送进来的 Markdown 文件：「用 ReaMD 打开」、分享、AirDrop 都算。
/// 系统每送来一个就调一次 `receive`：文件先进书库，再挂到 `pending` 上，首页看到以后直接盖上阅读页
/// （见 `HomeView`）。都在主线程上用。
@Observable
final class IncomingDocuments {
    /// 等着直接打开的文档。首页把它盖上屏幕以后调 `takePending()`
    private(set) var pending: MarkdownDocument?

    private let library: LibraryStore

    init(library: LibraryStore) {
        self.library = library
    }

    /// 系统送来一个文件。不是 Markdown 的不收。
    ///
    /// - 放在 Inbox、临时目录里的是别的 app 给的副本：书库里已经有一模一样的一份就打开那一行，没有就存一份自己的。
    /// - 其余的（文件 App 里「用 ReaMD 打开」）指向原文件，不复制；已经是书库里同一份文件的不再加第二行。
    func receive(_ url: URL) {
        guard Self.isMarkdown(url) else { return }
        let doc: MarkdownDocument?
        if StoredCopy.isDelivered(url) {
            if let existing = library.storedCopy(matching: url) {
                // 和书库里那份一模一样：这份多余的副本不留
                try? FileManager.default.removeItem(at: url)
                doc = existing
            } else {
                doc = StoredCopy.adopt(url).flatMap { library.add(url: $0.file, name: $0.name, storedCopy: true) }
            }
        } else {
            doc = library.add(url: url)
        }
        if let doc { pending = doc }
    }

    /// 取走等着打开的文档
    func takePending() -> MarkdownDocument? {
        defer { pending = nil }
        return pending
    }

    /// 只收 Markdown（`.md`、`.markdown` 这些）。纯文本不收：换行规则不一样，候选池里写明现在不做。
    /// 类型的标识和 `project.yml` 里声明文档类型用的是同一个
    private static func isMarkdown(_ url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension),
              let markdown = UTType("net.daringfireball.markdown") else { return false }
        return type.conforms(to: markdown)
    }
}
