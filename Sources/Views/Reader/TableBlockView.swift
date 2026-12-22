import MarkReaderCore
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
        ScrollView(.horizontal, showsIndicators: false) {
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
