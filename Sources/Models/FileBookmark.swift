import Foundation

/// 安全书签：凭它下次回到同一个文件或文件夹。都是阻塞调用。
/// 库文件夹那边有一套同样意思的 `VaultAccess`，它带回名字、还要列文件，没有并到这里。
enum FileBookmark {
    /// 给 `url` 建一个书签。先打开访问权，建完就关；以后用的时候再开。
    static func make(for url: URL) -> Data? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return try? url.bookmarkData()
    }

    /// 凭书签回到文件或文件夹。文件没了、权限收回了，返回 nil。
    /// 书签过期了也照样给出现在解析出来的地址，和原来处理书库、库文件夹的办法一样。
    static func resolve(_ bookmark: Data) -> URL? {
        var stale = false
        return try? URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil,
                        bookmarkDataIsStale: &stale)
    }

    /// 两个地址是不是同一个文件。路径里符号链接、`/private` 前缀的差别都去掉再比。
    static func sameFile(_ a: URL, _ b: URL) -> Bool {
        a.resolvingSymlinksInPath().path == b.resolvingSymlinksInPath().path
    }
}
