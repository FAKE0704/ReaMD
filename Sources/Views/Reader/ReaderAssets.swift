import MarkReaderCore
import SwiftUI

/// 图片从哪儿来
enum ImageSource {
    case file(URL)
    case remote(URL)
    /// 写出来的地址找不到文件
    case missing(String)

    /// 文件名，不带路径；显示不出来时给读者看
    var name: String {
        switch self {
        case .file(let url), .remote(let url): url.lastPathComponent
        case .missing(let source): source.split(separator: "/").last.map(String.init) ?? source
        }
    }
}

/// 阅读页从库里取东西的几样办法，由阅读页按当前这篇笔记配好，跟着排版参数传给各个块视图。
/// 不在库里读的文档一样都没有，用到只会得到「找不到」。
struct ReaderAssets {
    /// 这些扩展名当图片显示
    static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "svg", "heic", "heif", "bmp", "tiff", "avif"]

    /// `![[…]]` 里嵌的是不是图片：看目标写的扩展名。不是图片的要么是笔记，要么给个占位
    static func isImage(target: String) -> Bool {
        imageExtensions.contains((WikiTarget(target).path as NSString).pathExtension.lowercased())
    }

    /// 双链、嵌入的目标落到哪篇笔记、哪个标题
    var link: (String) -> VaultIndex.Link? = { _ in nil }
    /// Markdown 写法的链接 `[文字](目标)` 括号里的目标在库里指什么；不在库里读的文档没有
    var markdownLink: (String) -> VaultIndex.LinkTarget? = { _ in nil }
    /// 附件在库里的地址。写的是相对当前笔记的路径或文件名；找不到返回 nil
    var file: (String) -> URL? = { _ in nil }
    /// 读一篇笔记的正文
    var load: (VaultNote) async -> String? = { _ in nil }
    /// 嵌入链上已经展开过的笔记，从外往里；用它截断循环嵌入
    var embedded: [String] = []

    /// 嵌入链再往里一层：`note` 已经展开了
    func nesting(_ note: VaultNote) -> ReaderAssets {
        var inner = self
        inner.embedded.append(note.path)
        return inner
    }

    /// 正文里写的图片地址落到哪儿。http(s) 是远程图；其余按相对路径找：先看 `file`（库里的附件，或者读者给这份文档
    /// 选过的图片文件夹），找不到再看 app 自己的 Documents 目录（单份文档的书库把图片放在那儿）。
    func image(_ source: String) -> ImageSource {
        if source.hasPrefix("http://") || source.hasPrefix("https://"), let url = URL(string: source) { return .remote(url) }
        // 解析引擎会把路径里的空格这类字符写成 %20，找文件前还原
        let path = source.removingPercentEncoding ?? source
        // 写成 file:// 的图片不经过库的索引，按笔记里写的地址原样打开。这是有意的：读的是笔记作者写明的那个地址。
        // 只读，不往那儿写任何东西；沙盒不让读的地址打不开，显示成「找不到图片」
        if path.hasPrefix("file://"), let url = URL(string: path) { return .file(url) }
        if let url = file(path) { return .file(url) }
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let fallback = documents.appendingPathComponent(path)
        return FileManager.default.fileExists(atPath: fallback.path) ? .file(fallback) : .missing(path)
    }

    /// `![[图片.png]]` 的图片：目标可以是带路径的，也可以只写文件名
    func embeddedImage(_ target: String) -> ImageSource {
        let path = WikiTarget(target).path
        return file(path).map(ImageSource.file) ?? .missing(path)
    }
}

/// `![[图片|300]]` 里 `|` 后面的尺寸，单位是点。
enum EmbedSize {
    /// `300` 只限宽，`x200` 只限高，`300x200` 限在一个框里；写得不认识返回 nil。
    static func parse(_ argument: String?) -> CGSize? {
        guard let argument, !argument.isEmpty else { return nil }
        let parts = argument.lowercased().split(separator: "x", omittingEmptySubsequences: false)
        if parts.count == 1, let width = Double(parts[0]), width > 0 {
            return CGSize(width: width, height: .infinity)
        }
        guard parts.count == 2 else { return nil }
        let width = Double(parts[0])
        let height = Double(parts[1])
        if let width, let height, width > 0, height > 0 { return CGSize(width: width, height: height) }
        if parts[0].isEmpty, let height, height > 0 { return CGSize(width: .infinity, height: height) }
        return nil
    }
}
