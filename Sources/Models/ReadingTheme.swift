import SwiftUI

/// 一套阅读主题的颜色。同一款主题有深浅两套，`isDark` 说明这是哪一套。
struct ReadingTheme: Identifiable, Hashable {
    let id: String
    let name: String
    let background: Color
    let foreground: Color
    let secondary: Color
    let codeBackground: Color
    let accent: Color
    let isDark: Bool
}

/// 五款主题。每款配一套深色，纸是暖灰黑、羊皮是暖褐黑、护眼是墨绿黑；
/// 「经典」的深浅都用系统的语义色，跟着系统走；「夜间」只有深色，保持中性。
enum ThemeCatalog {
    struct Definition: Identifiable, Hashable {
        let id: String
        let name: String
        /// 这一款是不是靠开关决定跟不跟随系统切到深色（经典总是跟随，夜间总是深色）
        let switchesWithSystem: Bool
        let light: ReadingTheme
        let dark: ReadingTheme
    }

    static let all: [Definition] = [
        Definition(
            id: "paper", name: String(localized: "纸张"), switchesWithSystem: true,
            light: ReadingTheme(id: "paper", name: String(localized: "纸张"),
                                background: Color(red: 0.98, green: 0.97, blue: 0.94),
                                foreground: Color(red: 0.15, green: 0.14, blue: 0.12),
                                secondary: Color(red: 0.45, green: 0.43, blue: 0.40),
                                codeBackground: Color(red: 0.93, green: 0.92, blue: 0.88),
                                accent: .brown, isDark: false),
            dark: ReadingTheme(id: "paper", name: String(localized: "纸张"),
                               background: Color(red: 0.11, green: 0.10, blue: 0.09),
                               foreground: Color(red: 0.90, green: 0.88, blue: 0.84),
                               secondary: Color(red: 0.66, green: 0.64, blue: 0.61),
                               codeBackground: Color(red: 0.17, green: 0.16, blue: 0.14),
                               accent: Color(red: 0.78, green: 0.62, blue: 0.45), isDark: true)),
        Definition(
            id: "classic", name: String(localized: "经典"), switchesWithSystem: false,
            light: ReadingTheme(id: "classic", name: String(localized: "经典"), background: Color(uiColor: .systemBackground),
                                foreground: .primary, secondary: Color(uiColor: .secondaryLabel),
                                codeBackground: Color(uiColor: .secondarySystemBackground),
                                accent: .accentColor, isDark: false),
            dark: ReadingTheme(id: "classic", name: String(localized: "经典"), background: Color(uiColor: .systemBackground),
                               foreground: .primary, secondary: Color(uiColor: .secondaryLabel),
                               codeBackground: Color(uiColor: .secondarySystemBackground),
                               accent: .accentColor, isDark: true)),
        Definition(
            id: "sepia", name: String(localized: "羊皮"), switchesWithSystem: true,
            light: ReadingTheme(id: "sepia", name: String(localized: "羊皮"),
                                background: Color(red: 0.96, green: 0.90, blue: 0.78),
                                foreground: Color(red: 0.30, green: 0.20, blue: 0.10),
                                secondary: Color(red: 0.45, green: 0.33, blue: 0.20),
                                codeBackground: Color(red: 0.91, green: 0.84, blue: 0.68),
                                accent: .orange, isDark: false),
            dark: ReadingTheme(id: "sepia", name: String(localized: "羊皮"),
                               background: Color(red: 0.10, green: 0.08, blue: 0.06),
                               foreground: Color(red: 0.92, green: 0.85, blue: 0.75),
                               secondary: Color(red: 0.66, green: 0.57, blue: 0.47),
                               codeBackground: Color(red: 0.17, green: 0.13, blue: 0.10),
                               accent: Color(red: 0.85, green: 0.58, blue: 0.30), isDark: true)),
        Definition(
            id: "night", name: String(localized: "夜间"), switchesWithSystem: false,
            light: ReadingTheme(id: "night", name: String(localized: "夜间"),
                                background: Color(red: 0.07, green: 0.07, blue: 0.08),
                                foreground: Color(red: 0.85, green: 0.85, blue: 0.86),
                                secondary: Color(red: 0.58, green: 0.58, blue: 0.60),
                                codeBackground: Color(red: 0.13, green: 0.13, blue: 0.15),
                                accent: .blue, isDark: true),
            dark: ReadingTheme(id: "night", name: String(localized: "夜间"),
                               background: Color(red: 0.07, green: 0.07, blue: 0.08),
                               foreground: Color(red: 0.85, green: 0.85, blue: 0.86),
                               secondary: Color(red: 0.58, green: 0.58, blue: 0.60),
                               codeBackground: Color(red: 0.13, green: 0.13, blue: 0.15),
                               accent: .blue, isDark: true)),
        Definition(
            id: "green", name: String(localized: "护眼"), switchesWithSystem: true,
            light: ReadingTheme(id: "green", name: String(localized: "护眼"),
                                background: Color(red: 0.86, green: 0.91, blue: 0.85),
                                foreground: Color(red: 0.13, green: 0.20, blue: 0.14),
                                secondary: Color(red: 0.30, green: 0.38, blue: 0.31),
                                codeBackground: Color(red: 0.80, green: 0.86, blue: 0.79),
                                accent: .green, isDark: false),
            dark: ReadingTheme(id: "green", name: String(localized: "护眼"),
                               background: Color(red: 0.07, green: 0.10, blue: 0.08),
                               foreground: Color(red: 0.84, green: 0.91, blue: 0.84),
                               secondary: Color(red: 0.56, green: 0.66, blue: 0.58),
                               codeBackground: Color(red: 0.12, green: 0.17, blue: 0.14),
                               accent: Color(red: 0.45, green: 0.75, blue: 0.55), isDark: true)),
    ]

    /// 现在该用哪一套颜色：经典跟着系统的深浅色走；夜间一直是深色；其余的在系统是深色、开关又开着时用深色。
    static func theme(id: String, systemDark: Bool, followsSystem: Bool) -> ReadingTheme {
        let definition = all.first { $0.id == id } ?? all[1]
        switch definition.id {
        case "classic":
            return systemDark ? definition.dark : definition.light
        case "night":
            return definition.dark
        default:
            return systemDark && followsSystem ? definition.dark : definition.light
        }
    }
}
