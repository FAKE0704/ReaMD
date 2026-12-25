import ReaMDCore
import SwiftUI

/// 文件树的几行：文件夹点一下展开或收起，展开的内容跟在后面、缩进一级；笔记点一下去读（行见 `NoteRow`）。
/// 缩进每级 14 点、第 5 级封顶，第二级起画引导线（见 `TreeIndent`）；文件夹右边是它里面一共有几篇笔记。
struct VaultTreeRows: View {
    let entries: [VaultEntry]
    /// 嵌套深度，决定缩进
    let depth: Int
    /// 展开着的文件夹，由 `VaultStore` 按库记着
    let expanded: Set<String>
    let toggle: (String) -> Void
    let open: (VaultNote) -> Void

    /// 每深一级缩进多少
    static let indent: CGFloat = 14
    /// 缩到第几级为止：再深也不再往右挤
    static let maxDepth = 5

    var body: some View {
        ForEach(entries) { entry in
            row(entry)
            if let children = entry.children, expanded.contains(entry.path) {
                VaultTreeRows(entries: children, depth: depth + 1, expanded: expanded, toggle: toggle, open: open)
            }
        }
    }

    @ViewBuilder private func row(_ entry: VaultEntry) -> some View {
        if entry.isFolder {
            folderRow(entry)
        } else {
            NoteRow(note: VaultNote(path: entry.path), detail: .nameOnly, depth: depth) { open(VaultNote(path: entry.path)) }
        }
    }

    private func folderRow(_ entry: VaultEntry) -> some View {
        let isOpen = expanded.contains(entry.path)
        return Button {
            toggle(entry.path)
        } label: {
            HStack(spacing: 8) {
                TreeIndent(depth: depth)
                Image(systemName: "folder.fill")
                    .foregroundStyle(Color.accentColor)
                Text(entry.name)
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if entry.noteCount > 0 {
                    Text("\(entry.noteCount)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Color.secondary)
                }
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.secondary)
                    .rotationEffect(.degrees(isOpen ? 90 : 0))
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
            // 分隔线从行的最左边画起，不跟着图标缩进
            .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
        }
        // 标签就是文件夹名：测试和别处都按名字找行，篇数和箭头不进标签
        .accessibilityLabel(entry.name)
        .accessibilityValue(isOpen ? String(localized: "展开") : String(localized: "收起"))
        .accessibilityHint(isOpen ? String(localized: "收起这个文件夹") : String(localized: "展开这个文件夹"))
        .animation(.default, value: isOpen)
    }
}
