import Foundation

/// 有序列表各级的编号写法：第一层 `1.`，第二层 `a.`，第三层 `i.`，再往下轮回来。
public enum ListLabels {
    public static func ordered(_ number: Int, depth: Int, delimiter: Character) -> String {
        switch ((depth % 3) + 3) % 3 {
        case 1: return letters(number) + String(delimiter)
        case 2: return (roman(number) ?? String(number)) + String(delimiter)
        default: return String(number) + String(delimiter)
        }
    }

    /// 1 是 a，26 是 z，27 是 aa。
    static func letters(_ number: Int) -> String {
        guard number > 0 else { return String(number) }
        var rest = number
        var out = ""
        while rest > 0 {
            rest -= 1
            out = String(UnicodeScalar(97 + UInt8(rest % 26))) + out
            rest /= 26
        }
        return out
    }

    /// 小写的罗马数字，1 是 i、4 是 iv、9 是 ix；4000 起写不了，返回 nil。
    static func roman(_ number: Int) -> String? {
        let table: [(Int, String)] = [
            (1000, "m"), (900, "cm"), (500, "d"), (400, "cd"), (100, "c"), (90, "xc"),
            (50, "l"), (40, "xl"), (10, "x"), (9, "ix"), (5, "v"), (4, "iv"), (1, "i"),
        ]
        guard number > 0, number < 4000 else { return nil }
        var rest = number
        var out = ""
        for (value, symbol) in table {
            while rest >= value {
                out += symbol
                rest -= value
            }
        }
        return out
    }
}
