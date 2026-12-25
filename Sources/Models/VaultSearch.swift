import Foundation
import ReaMDCore

/// 首页的搜索：输入的文字出现在笔记名或所在文件夹里就算命中，结果始终是笔记。
/// 名字命中的排在前面，各组里按路径排（和文件树一个次序）。命中的位置另算给行里衬底色（见 `NoteRow`）。
enum VaultSearch {
    static func search(_ query: String, in notes: [VaultNote]) -> [VaultNote] {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return [] }
        return notes.compactMap { note -> (note: VaultNote, inName: Bool)? in
            let inName = !ranges(of: query, in: note.name).isEmpty
            let inFolder = note.folder.map { !ranges(of: query, in: $0).isEmpty } ?? false
            return inName || inFolder ? (note, inName) : nil
        }
        .sorted { a, b in
            if a.inName != b.inName { return a.inName }
            return a.note.path.localizedStandardCompare(b.note.path) == .orderedAscending
        }
        .map(\.note)
    }

    /// `query` 在 `text` 里的每一处，大小写不敏感。一个字也找（文内搜索要两个字起，这里不设门槛）
    static func ranges(of query: String, in text: String) -> [Range<String.Index>] {
        var found: [Range<String.Index>] = []
        var start = text.startIndex
        while let range = text.range(of: query, options: .caseInsensitive, range: start..<text.endIndex) {
            found.append(range)
            start = range.upperBound
        }
        return found
    }
}
