import Foundation
import MarkReaderCore

/// 阅读进度：比例怎么算，每篇读到哪存在哪。`ReaderView` 只管什么时候读、什么时候写。
enum ReaderProgress {
    /// 离开头、结尾这么近就不算读到了别处：这种位置不记，下次从头上开始
    static let start: CGFloat = 0.005
    static let end: CGFloat = 0.995

    /// 读过的比例：已经滚过的距离除以一共能滚的距离，滚到底正好是 1。
    /// 正文不满一屏、不用滚就读完了也是 1；还没排版是 0。
    static func fraction(offset: CGFloat, contentHeight: CGFloat, viewportHeight: CGFloat) -> CGFloat {
        guard contentHeight > 0 else { return 0 }
        let scrollable = contentHeight - viewportHeight
        guard scrollable > 0 else { return 1 }
        return min(1, max(0, offset / scrollable))
    }

    /// 每篇读到哪：一个 JSON 字典，键是笔记的 id，值是读到的位置（见 `ReadingPosition`）。
    enum Store {
        static func position(of id: UUID, in raw: String) -> ReadingPosition? {
            positions(in: raw)[id.uuidString]
        }

        /// 把位置记进去；`position` 是 nil 就把它去掉。不用改时返回 nil。
        static func raw(_ raw: String, setting position: ReadingPosition?, for id: UUID) -> String? {
            var positions = positions(in: raw)
            if let old = positions[id.uuidString], let position, old.anchor == position.anchor,
               abs(old.offset - position.offset) < 1 { return nil }
            positions[id.uuidString] = position
            guard let data = try? JSONEncoder().encode(positions) else { return nil }
            return String(data: data, encoding: .utf8)
        }

        private static func positions(in raw: String) -> [String: ReadingPosition] {
            raw.data(using: .utf8).flatMap { try? JSONDecoder().decode([String: ReadingPosition].self, from: $0) } ?? [:]
        }
    }
}
