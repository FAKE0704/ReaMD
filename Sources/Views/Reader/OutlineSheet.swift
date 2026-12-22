import MarkReaderCore
import SwiftUI

/// 大纲抽屉：按层级缩进列出所有标题，点一项滚到那个标题。现在读到的章节标出来，打开时滚到它。
struct OutlineSheet: View {
    let outline: [OutlineEntry]
    let theme: ReadingTheme
    /// 现在读到的章节（那个标题的路径）
    var current: [Int]? = nil
    let onSelect: ([Int]) -> Void

    var body: some View {
        NavigationStack {
            Group {
                if outline.isEmpty {
                    ContentUnavailableView("没有标题", systemImage: "list.bullet.indent",
                                           description: Text("这篇文档里没有 # 开头的标题"))
                } else {
                    ScrollViewReader { proxy in
                        List(outline) { entry in
                            let isCurrent = entry.path == current
                            Button { onSelect(entry.path) } label: {
                                Text(entry.text)
                                    .font(.system(size: 16, weight: isCurrent || entry.level <= 2 ? .semibold : .regular))
                                    .foregroundStyle(theme.foreground)
                                    .lineLimit(2)
                                    .padding(.leading, CGFloat(max(entry.level, 1) - 1) * 14)
                            }
                            .listRowBackground(isCurrent ? theme.accent.opacity(0.14) : Color.clear)
                            .accessibilityValue(isCurrent ? String(localized: "正在读") : "")
                            .id(entry.id)
                        }
                        .scrollContentBackground(.hidden)
                        .onAppear {
                            if let current, let entry = outline.first(where: { $0.path == current }) {
                                proxy.scrollTo(entry.id, anchor: .center)
                            }
                        }
                    }
                }
            }
            .background(theme.background)
            .navigationTitle("大纲")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
