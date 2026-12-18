import Foundation
import Observation

@Observable
final class LibraryStore {
    private static let key = "markreader.library.v1"

    var documents: [MarkdownDocument] = [] {
        didSet { persist() }
    }

    private static let seededKey = "markreader.seeded.v1"

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let docs = try? JSONDecoder().decode([MarkdownDocument].self, from: data) {
            documents = docs
        }
        seedSampleIfNeeded()
    }

    /// 首次启动：把内置示例文档写入 Documents 并加入书库（首启非空屏）
    private func seedSampleIfNeeded() {
        guard !UserDefaults.standard.bool(forKey: Self.seededKey) else { return }
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = docs.appendingPathComponent("欢迎使用 MarkReader.md")
        try? SampleDocument.text.write(to: url, atomically: true, encoding: .utf8)
        add(url: url)
        UserDefaults.standard.set(true, forKey: Self.seededKey)
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(documents) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }

    func add(url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let bookmark = try? url.bookmarkData() else { return }
        let doc = MarkdownDocument(name: url.deletingPathExtension().lastPathComponent, bookmark: bookmark)
        documents.insert(doc, at: 0)
    }

    func resolve(_ doc: MarkdownDocument) -> URL? {
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: doc.bookmark,
                                 options: [], relativeTo: nil,
                                 bookmarkDataIsStale: &stale) else { return nil }
        return url
    }

    func read(_ doc: MarkdownDocument) -> String? {
        guard let url = resolve(doc) else { return nil }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        markOpened(doc)
        return try? String(contentsOf: url, encoding: .utf8)
    }

    func remove(_ doc: MarkdownDocument) {
        documents.removeAll { $0.id == doc.id }
    }

    private func markOpened(_ doc: MarkdownDocument) {
        if let i = documents.firstIndex(where: { $0.id == doc.id }) {
            documents[i].lastOpenedAt = Date()
        }
    }
}
