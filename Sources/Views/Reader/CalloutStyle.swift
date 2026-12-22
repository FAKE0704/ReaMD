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
        "note": String(localized: "笔记"), "abstract": String(localized: "摘要"), "summary": String(localized: "摘要"), "tldr": String(localized: "摘要"), "info": String(localized: "信息"), "todo": String(localized: "待办"),
        "tip": String(localized: "提示"), "hint": String(localized: "提示"), "important": String(localized: "重要"), "success": String(localized: "成功"), "check": String(localized: "完成"), "done": String(localized: "完成"),
        "question": String(localized: "问题"), "help": String(localized: "帮助"), "faq": String(localized: "常见问题"), "warning": String(localized: "注意"), "attention": String(localized: "注意"), "caution": String(localized: "警告"),
        "failure": String(localized: "失败"), "fail": String(localized: "失败"), "missing": String(localized: "缺失"), "danger": String(localized: "危险"), "error": String(localized: "错误"), "bug": String(localized: "缺陷"),
        "example": String(localized: "示例"), "quote": String(localized: "引用"), "cite": String(localized: "引用"),
    ]

    /// 这个类型的颜色、图标和默认标题；不认识的类型是 `nil`
    static func look(for type: String) -> Look? {
        guard let group = groups.first(where: { $0.names.contains(type) }), let title = titles[type] else { return nil }
        return Look(color: group.color, icon: group.icon, title: title)
    }
}
