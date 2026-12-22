import MarkReaderCore
import SwiftUI

/// 文件树的几行：文件夹点一下展开或收起，展开的内容跟在后面、缩进一级；笔记点一下去读。
struct VaultTreeRows: View {
    let entries: [VaultEntry]
    /// 嵌套深度，决定缩进
    let depth: Int
    @Binding var expanded: Set<String>
    let open: (VaultNote) -> Void

    var body: some View {
        ForEach(entries) { entry in
            row(entry)
            if let children = entry.children, expanded.contains(entry.path) {
                VaultTreeRows(entries: children, depth: depth + 1, expanded: $expanded, open: open)
            }
        }
    }

    private func row(_ entry: VaultEntry) -> some View {
        Button {
            if entry.isFolder {
                if expanded.contains(entry.path) { expanded.remove(entry.path) } else { expanded.insert(entry.path) }
            } else {
                open(VaultNote(path: entry.path))
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: entry.isFolder ? "folder.fill" : "doc.text")
                    .foregroundStyle(entry.isFolder ? Color.accentColor : Color.secondary)
                // 按钮标签里的文字默认是强调色；`.primary`、`.secondary` 也是相对它取的，所以要写明颜色
                Text(entry.name)
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
                    .accessibilityValue(entry.isFolder ? (expanded.contains(entry.path) ? String(localized: "展开") : String(localized: "收起")) : "")
                Spacer()
                if entry.isFolder {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.secondary)
                        .rotationEffect(.degrees(expanded.contains(entry.path) ? 90 : 0))
                        .accessibilityHidden(true)
                }
            }
            .padding(.leading, CGFloat(depth) * 16)
            .contentShape(Rectangle())
            // 分隔线从行的最左边画起，不跟着图标缩进
            .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
        }
        .accessibilityHint(entry.isFolder ? (expanded.contains(entry.path) ? String(localized: "收起这个文件夹") : String(localized: "展开这个文件夹")) : "")
        .animation(.default, value: expanded.contains(entry.path))
    }
}
