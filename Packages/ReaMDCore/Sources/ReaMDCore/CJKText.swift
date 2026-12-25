import Foundation

/// 中文排版的几个判断。
enum CJKText {
    /// 全角字符：汉字、假名、谚文、全角标点，以及中文里照样占全角的弯引号、破折号、省略号。
    static func isWide(_ character: Character) -> Bool {
        guard character.unicodeScalars.count == 1, let scalar = character.unicodeScalars.first else { return false }
        switch scalar.value {
        case 0x2018...0x201D, 0x2014, 0x2026,
             0x2E80...0x9FFF,      // 部首到汉字，含注音、假名、CJK 标点
             0xAC00...0xD7AF,      // 谚文
             0xF900...0xFAFF,      // 兼容汉字
             0xFE30...0xFE4F,      // 竖排形式的标点
             0xFF00...0xFFEF:      // 全角字符
            return true
        default:
            return false
        }
    }
}
