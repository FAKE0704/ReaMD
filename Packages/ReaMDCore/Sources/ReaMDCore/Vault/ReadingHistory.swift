import Foundation

/// 阅读记录：每个库里最近读过哪些笔记。每篇读到哪由进度记忆另管。
/// 库用什么都行，调用方给一个认得出这个库的键，比如库根目录的路径。
public struct ReadingHistory: Codable, Hashable, Sendable {
    /// 每个库最多留这么多篇，超出时最久没读的先挤出去
    public static let limit = 30

    public struct Entry: Codable, Hashable, Sendable {
        public let note: String
        public let openedAt: Date

        public init(note: String, openedAt: Date) {
            self.note = note
            self.openedAt = openedAt
        }
    }

    /// 库 → 读过的笔记，久读的在前、新读的在后
    private var vaults: [String: [Entry]]

    public init() {
        vaults = [:]
    }

    /// 打开了一篇笔记：排到最前；原来记过的挪到最前，不重复
    public mutating func record(_ note: String, in vault: String, at date: Date = Date()) {
        var entries = vaults[vault] ?? []
        entries.removeAll { $0.note == note }
        entries.append(Entry(note: note, openedAt: date))
        if entries.count > Self.limit { entries.removeFirst(entries.count - Self.limit) }
        vaults[vault] = entries
    }

    /// 这个库里最近读过的笔记，最近读的在前
    public func recentNotes(in vault: String, limit: Int = Self.limit) -> [String] {
        recentEntries(in: vault, limit: limit).map(\.note)
    }

    /// 同上，带每篇打开的时间（首页「最近阅读」那几行用）
    public func recentEntries(in vault: String, limit: Int = Self.limit) -> [Entry] {
        Array((vaults[vault] ?? []).reversed().prefix(limit))
    }
}
