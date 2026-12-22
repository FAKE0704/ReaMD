import Foundation
import Markdown

/// 源文件里的一个位置。行从 1 起；列是行内的 UTF-8 字节序号，从 1 起。换行按 LF 计。
public struct SourcePosition: Hashable, Sendable, Comparable {
    public let line: Int
    public let column: Int

    public init(line: Int, column: Int) {
        self.line = line
        self.column = column
    }

    /// 先比行、再比列
    public static func < (lhs: SourcePosition, rhs: SourcePosition) -> Bool {
        (lhs.line, lhs.column) < (rhs.line, rhs.column)
    }

    /// 引擎给出的位置
    init(_ location: SourceLocation) {
        self.init(line: location.line, column: location.column)
    }
}

/// 源文件里的一段，上界不含在内。
public struct SourceSpan: Hashable, Sendable {
    public let lower: SourcePosition
    public let upper: SourcePosition

    public init(lower: SourcePosition, upper: SourcePosition) {
        self.lower = lower
        self.upper = upper
    }

    /// 这一段占用的最后一行。上界落在行首时，上界本身已经算下一行。
    public var lastLine: Int {
        upper.column == 1 ? upper.line - 1 : upper.line
    }
}
