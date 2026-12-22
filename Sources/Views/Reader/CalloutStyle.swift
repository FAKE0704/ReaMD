import SwiftUI

/// 提示框认识的类型：Obsidian 的那几类和它们的别名。同一类共用颜色和图标，各有各的默认标题。
enum CalloutStyle {
    struct Look {
        let color: Color
        let icon: String
        /// 没写标题时显示的
        let title: String
    }

    private static let groups: [(names: [String], color: Color, icon: String)] = [
        (["note"], .blue, "note.text"),
        (["abstract", "summary", "tldr"], .cyan, "rectangle.stack"),
        (["info"], .blue, "info.circle"),
        (["todo"], .blue, "checkmark.circle"),
        (["tip", "hint"], .cyan, "lightbulb"),
        (["important"], .indigo, "lightbulb"),
        (["success", "check", "done"], .green, "checkmark.circle"),
        (["question", "help", "faq"], .orange, "questionmark.circle"),
        (["warning", "attention"], .orange, "exclamationmark.triangle"),
        (["caution"], .yellow, "exclamationmark.triangle"),
        (["failure", "fail", "missing"], .red, "xmark.circle"),
        (["danger", "error"], .red, "bolt"),
        (["bug"], .pink, "ladybug"),
        (["example"], .purple, "list.bullet"),
        (["quote", "cite"], .gray, "quote.opening"),
    ]

    private static let titles: [String: String] = [
        "note": "笔记", "abstract": "摘要", "summary": "摘要", "tldr": "摘要", "info": "信息", "todo": "待办",
        "tip": "提示", "hint": "提示", "important": "重要", "success": "成功", "check": "完成", "done": "完成",
        "question": "问题", "help": "帮助", "faq": "常见问题", "warning": "注意", "attention": "注意", "caution": "警告",
        "failure": "失败", "fail": "失败", "missing": "缺失", "danger": "危险", "error": "错误", "bug": "缺陷",
        "example": "示例", "quote": "引用", "cite": "引用",
    ]

    /// 这个类型的颜色、图标和默认标题；不认识的类型是 `nil`
    static func look(for type: String) -> Look? {
        guard let group = groups.first(where: { $0.names.contains(type) }), let title = titles[type] else { return nil }
        return Look(color: group.color, icon: group.icon, title: title)
    }
}
