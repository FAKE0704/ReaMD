import Foundation
import Observation
import UniformTypeIdentifiers

/// 单份文档的书库：一份份加进来的 Markdown 文件，每份记一个书签。
/// 加进来的文件指向原文件；只有别的 app 分享进来的文件在这里存副本（见 `StoredCopy`）。
/// 都在主线程上用。
@Observable
final class LibraryStore {
    private static let key = "reamd.library.v1"

    var documents: [MarkdownDocument] = [] {
        didSet { persist() }
    }

    /// 示例文档的版本。改了 `SampleDocument` 就加一，已有的安装才会拿到新版。
    private static let sampleVersion = 4
    private static let seededKey = "reamd.seeded.v\(sampleVersion)"
    private static let sampleName = String(localized: "欢迎使用 ReaMD")

    /// 加进书库、重新指定的文件选择器里能选的类型
    static let importableTypes: [UTType] = [.text, .data]

    /// 图片文件夹，按书签记：解析过一次的地址，和其中访问权是我们开的（书签）。没有文档再用它的时候才关
    /// （见 `releaseUnusedImageFolders`）。
    private var imageFolders: [Data: URL] = [:]
    private var accessedByUs: Set<Data> = []

    init() {
        StorageKeys.migrateOldNames()
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let docs = try? JSONDecoder().decode([MarkdownDocument].self, from: data) {
            documents = docs
        }
        seedSampleIfNeeded()
        #if DEBUG
        // 调试参数 `-reamd.forget <名字>`：把书库里同名的文档移除，界面测试收尾用
        for name in ReaderDebugOptions().forgets { forget(named: name) }
        #endif
    }

    /// 首次启动：把内置示例文档写入 Documents 并加入书库（首启非空屏）
    private func seedSampleIfNeeded() {
        guard !UserDefaults.standard.bool(forKey: Self.seededKey) else { return }
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = docs.appendingPathComponent("\(Self.sampleName).md")
        try? SampleDocument.text.write(to: url, atomically: true, encoding: .utf8)
        // 换新版示例时，书库里的旧版不留第二份
        documents.removeAll { $0.name == Self.sampleName }
        add(url: url)
        UserDefaults.standard.set(true, forKey: Self.seededKey)
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(documents) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }

    // MARK: - 加进来、移出去

    /// 把一个文件加进书库，指向它本身（不复制）。`name` 不写就用文件名。
    /// 书库里已经有同一个文件了就不再加第二行，返回原来那一行。
    /// 书签建不出来（文件已经不在、没有访问权）返回 nil。
    @discardableResult
    func add(url: URL, name: String? = nil, storedCopy: Bool = false) -> MarkdownDocument? {
        if let existing = document(at: url) { return existing }
        guard let bookmark = FileBookmark.make(for: url) else { return nil }
        var doc = MarkdownDocument(name: name ?? url.deletingPathExtension().lastPathComponent, bookmark: bookmark)
        doc.isStoredCopy = storedCopy ? true : nil
        documents.insert(doc, at: 0)
        return doc
    }

    /// 书库里指向这个文件的文档；没有就是 nil
    func document(at url: URL) -> MarkdownDocument? {
        documents.first { doc in resolve(doc).map { FileBookmark.sameFile($0, url) } ?? false }
    }

    /// 这份文档在书库里现在的样子。阅读页手里的一份是打开那一刻抄的；给它换过文件、选过图片文件夹以后，
    /// 新的书签在书库里那一行上。这一行已经不在书库里了，就还是传进来的这份
    func current(_ doc: MarkdownDocument) -> MarkdownDocument {
        documents.first { $0.id == doc.id } ?? doc
    }

    /// 书库里和这个文件内容一样的一份副本：同一个文件从微信再发一次，不该多出第二行。
    /// 只和 app 自己存的副本比，不去读指向原文件的那些
    func storedCopy(matching url: URL) -> MarkdownDocument? {
        guard let data = FileManager.default.contents(atPath: url.path) else { return nil }
        return documents.first { doc in
            doc.isStoredCopy == true && resolve(doc).flatMap { FileManager.default.contents(atPath: $0.path) } == data
        }
    }

    /// 从书库里移除。app 自己存的副本连文件一起删；指向原文件的只移除这一行，不动文件。
    func remove(_ doc: MarkdownDocument) {
        documents.removeAll { $0.id == doc.id }
        releaseUnusedImageFolders()
        if doc.isStoredCopy == true, let url = FileBookmark.resolve(doc.bookmark) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// 书库里名字叫 `name` 的文档都移除
    func forget(named name: String) {
        for doc in documents where doc.name == name { remove(doc) }
    }

    /// 书库里这份文档换了地方：改成指向 `url`。读到的位置、加进来的时间都还认它（id 没变）；
    /// 原来给图片选的文件夹是老位置的，一并作废。书签建不出来（或者这一行已经不在书库里）返回 false。
    @discardableResult
    func relocate(_ doc: MarkdownDocument, to url: URL) -> Bool {
        guard let bookmark = FileBookmark.make(for: url),
              let index = documents.firstIndex(where: { $0.id == doc.id }) else { return false }
        documents[index].bookmark = bookmark
        documents[index].name = url.deletingPathExtension().lastPathComponent
        documents[index].isStoredCopy = nil
        documents[index].imageFolderBookmark = nil
        releaseUnusedImageFolders()
        return true
    }

    // MARK: - 读

    func resolve(_ doc: MarkdownDocument) -> URL? {
        FileBookmark.resolve(doc.bookmark)
    }

    func read(_ doc: MarkdownDocument) -> String? {
        guard let url = resolve(doc) else { return nil }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        markOpened(doc)
        return try? String(contentsOf: url, encoding: .utf8)
    }

    private func markOpened(_ doc: MarkdownDocument) {
        if let i = documents.firstIndex(where: { $0.id == doc.id }) {
            documents[i].lastOpenedAt = Date()
        }
    }

    // MARK: - 同目录的图片

    /// 读者给这份文档选了图片所在的文件夹：记住授权，之后按它找相对路径写的图片
    func grantImageFolder(_ folder: URL, for doc: MarkdownDocument) {
        guard let bookmark = FileBookmark.make(for: folder),
              let index = documents.firstIndex(where: { $0.id == doc.id }) else { return }
        documents[index].imageFolderBookmark = bookmark
        releaseUnusedImageFolders()
    }

    /// 这份文档授权过的图片文件夹。没选过，或者文件夹被移走了、权限被收回了，返回 nil。
    /// 文件夹的访问权开了先不关，等到没有文档再用它才关：图片是在后台读的，等到读的时候再开就来不及了。
    func imageFolder(of doc: MarkdownDocument) -> URL? {
        guard let bookmark = current(doc).imageFolderBookmark else { return nil }
        if let folder = imageFolders[bookmark] { return folder }
        guard let folder = FileBookmark.resolve(bookmark) else { return nil }
        if folder.startAccessingSecurityScopedResource() { accessedByUs.insert(bookmark) }
        imageFolders[bookmark] = folder
        return folder
    }

    /// 阅读页里找图片和附件用：从 `doc` 出发，写出来的相对路径在它授权过的文件夹里的地址。
    /// 没授权过、或者那儿没有这个文件，返回 nil。只认文件夹里面的相对路径，`..` 和绝对地址都不给。
    func fileResolver(for doc: MarkdownDocument) -> (String) -> URL? {
        guard let folder = imageFolder(of: doc) else { return { _ in nil } }
        return { path in
            guard let relative = Self.insideFolder(path) else { return nil }
            let url = folder.appendingPathComponent(relative)
            return FileManager.default.fileExists(atPath: url.path) ? url : nil
        }
    }

    /// `path` 是不是文件夹里面的相对路径（不是绝对地址、不往上层走）。是的话返回规整以后的样子
    private static func insideFolder(_ path: String) -> String? {
        let parts = path.split(separator: "/", omittingEmptySubsequences: true)
        guard !path.hasPrefix("/"), !parts.isEmpty, !parts.contains("..") else { return nil }
        return parts.joined(separator: "/")
    }

    /// 收回已经没有文档在用的图片文件夹：访问权是我们开的就关掉，解析出来的地址也不再留
    private func releaseUnusedImageFolders() {
        let inUse = Set(documents.compactMap(\.imageFolderBookmark))
        for (bookmark, folder) in imageFolders where !inUse.contains(bookmark) {
            if accessedByUs.contains(bookmark) { folder.stopAccessingSecurityScopedResource() }
            accessedByUs.remove(bookmark)
            imageFolders.removeValue(forKey: bookmark)
        }
    }
}
