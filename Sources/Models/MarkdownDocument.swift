import Foundation

struct MarkdownDocument: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var bookmark: Data          // security-scoped bookmark to the file
    var addedAt: Date = Date()
    var lastOpenedAt: Date? = nil
    /// 同目录图片所在的文件夹的书签。图片找不到、读者选过一次文件夹才有（见 `LibraryStore.grantImageFolder`）。
    var imageFolderBookmark: Data? = nil
    /// 这份文档是不是 app 自己存的副本（从别的 app 分享进来的文件）：是的话，从书库里移除时连文件一起删。
    /// 指向原文件的文档、这个字段出现之前存下来的文档都是 nil。
    var isStoredCopy: Bool? = nil
}
