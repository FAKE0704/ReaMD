import ReaMDCore
import SwiftUI

/// 表格：Grid 排版，比栏宽时横向滚动；表头加粗，各行之间有分割线，
/// 每列按 `ColumnAlignment` 对齐，单元格内容是行内节点。
struct TableBlockView: View {
    let table: MarkdownTable
    let style: ReaderStyle

    private var columnCount: Int {
        max(1, table.head.count, table.body.map(\.count).max() ?? 0)
    }

    var body: some View {
        // 右边还有列时右缘渐隐一下（见 `OverflowingScroll`）
        OverflowingScroll(tint: style.theme.background) {
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 8) {
                GridRow {
                    ForEach(0..<columnCount, id: \.self) { column in
                        cell(table.head, number: -1, at: column, header: true)
                    }
                }
                Divider().gridCellUnsizedAxes(.horizontal)
                ForEach(Array(table.body.enumerated()), id: \.offset) { index, row in
                    GridRow {
                        ForEach(0..<columnCount, id: \.self) { column in
                            cell(row, number: index, at: column, header: false)
                        }
                    }
                    if index < table.body.count - 1 {
                        Divider().gridCellUnsizedAxes(.horizontal)
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    /// 不足的列用空格子补齐，保证每行一样宽
    @ViewBuilder
    /// `number` 是这一行的序号，-1 是表头
    private func cell(_ row: [[InlineNode]], number: Int, at column: Int, header: Bool) -> some View {
        let text = column < row.count
            ? style.inCell(row: number, column: column)
                .inline(row[column], fontSize: style.smallSize, weight: header ? .bold : .regular)
            : Text("")
        text
            // 第一列限到阅读栏的一半、允许换行：第一列一长就把别的列全顶到屏幕外，读者不知道右边还有（12-23 前端评审）
            // 评审建议把第一列限到半栏宽并换行：没做。横向滚动区里 Grid 按理想尺寸量格子，限宽后要么截成「…」、
            // 要么行高不跟着长（12-23 两种都试过，截图在 .build/证据-12-23/shots/wide-*.png）；
            // 「不知道右边还有」由右缘的渐隐提示（见 `OverflowingScroll`）解决
            .gridCellAnchor(anchor(for: column))
            .padding(.vertical, 2)
    }

    private func anchor(for column: Int) -> UnitPoint {
        guard column < table.alignments.count else { return .leading }
        switch table.alignments[column] {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }
}
