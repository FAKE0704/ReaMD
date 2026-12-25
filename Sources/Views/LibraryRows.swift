import ReaMDCore
import SwiftUI

/// 首页里的一行笔记：一个组件，按场合给不同的密度（12-23 前端评审：文件树里的笔记只有名字，最近阅读里的
/// 却有文件夹和进度，两种行差太多）。文件树里的只列名字——文件夹就在它上面一层，不用再说一遍；
/// 继续阅读、最近阅读、搜索结果里的多一行所在文件夹，在读的带进度。名字最多两行，长名字不再截成一行。
struct NoteRow: View {
    enum Detail { case nameOnly, withFolder }

    let note: VaultNote
    var detail: Detail = .withFolder
    /// 在文件树里的深度：决定缩进和引导线
    var depth = 0
    /// 读到百分之几（0...1）；没在读是 nil
    var progress: Double? = nil
    /// 最近一次打开的时间；最近阅读里带着
    var openedAt: Date? = nil
    /// 搜索词：名字和文件夹里命中的地方衬底色
    var highlight: String? = nil
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 10) {
                if depth > 0 { TreeIndent(depth: depth) }
                Image(systemName: "doc.text")
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    highlighted(note.name)
                        .foregroundStyle(Color.primary)
                        .lineLimit(2)
                    if detail == .withFolder {
                        HStack(spacing: 4) {
                            highlighted(note.folder ?? String(localized: "库根目录"))
                            if let openedAt {
                                Text(openedAt, format: .relative(presentation: .named))
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(Color.secondary)
                        .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                if let progress {
                    Text("\(Int(progress * 100))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Color.secondary)
                }
            }
            .padding(.vertical, 2)
            // 分隔线从行的最左边画起，不跟着图标缩进
            .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
        }
    }

    /// 没有搜索词就是普通文字；有的话命中的几处衬上底色
    private func highlighted(_ string: String) -> Text {
        guard let highlight, highlight.isEmpty == false else { return Text(string) }
        var attributed = AttributedString(string)
        // 先在纯文本上找出每一处是第几个到第几个字，再在属性字符串里一个字一个字地走过去（和文内搜索的高亮同一个办法）
        let spans = VaultSearch.ranges(of: highlight, in: string).map {
            (string.distance(from: string.startIndex, to: $0.lowerBound), string.distance(from: string.startIndex, to: $0.upperBound))
        }
        var cursor = attributed.startIndex
        var position = 0
        for (start, end) in spans {
            while position < start, cursor < attributed.endIndex {
                cursor = attributed.index(afterCharacter: cursor)
                position += 1
            }
            var to = cursor
            while position < end, to < attributed.endIndex {
                to = attributed.index(afterCharacter: to)
                position += 1
            }
            attributed[cursor..<to].backgroundColor = Color.accentColor.opacity(0.22)
            cursor = to
        }
        return Text(attributed)
    }
}

/// 文件树里的缩进：每级一格，第二级起格子里画一道很淡的竖线当引导线——层级一眼看得出，
/// 不用一直往右挤。第 `VaultTreeRows.maxDepth` 级以后不再缩，深目录也不把名字挤没（12-23 前端评审）
struct TreeIndent: View {
    let depth: Int

    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<min(depth, VaultTreeRows.maxDepth), id: \.self) { level in
                Rectangle()
                    .fill(level >= 1 ? Color(uiColor: .separator) : .clear)
                    .frame(width: 1)
                    .padding(.vertical, 6)
                    .frame(width: VaultTreeRows.indent)
            }
        }
        .accessibilityHidden(true)
    }
}

extension VaultEntry {
    /// 这个文件夹里一共有几篇笔记，连子文件夹里的也算。只数直接放着的，只装子文件夹的文件夹会显示 0，看着像空的
    var noteCount: Int {
        children?.reduce(0) { $0 + ($1.isFolder ? $1.noteCount : 1) } ?? 0
    }
}

/// 「继续阅读」那一行：最近一篇在读的笔记。名字大一号，下一行是文件夹，底下一条细进度线带着百分比
struct ContinueRow: View {
    let entry: VaultStore.RecentEntry
    let progress: Double
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 6) {
                Text(entry.note.name)
                    .font(.headline)
                    .foregroundStyle(Color.primary)
                    .lineLimit(2)
                Text(entry.note.folder ?? String(localized: "库根目录"))
                    .font(.caption)
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
                HStack(spacing: 8) {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.secondary.opacity(0.2))
                            Capsule().fill(Color.accentColor).frame(width: max(3, g.size.width * progress))
                        }
                    }
                    .frame(height: 3)
                    Text("\(Int(progress * 100))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Color.secondary)
                }
            }
            .padding(.vertical, 4)
            .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
        }
        .accessibilityIdentifier("continue-reading")
    }
}
