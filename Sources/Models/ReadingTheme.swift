import SwiftUI

struct ReadingTheme: Identifiable, Hashable {
    let id: String
    let name: String
    let background: Color
    let foreground: Color
    let secondary: Color
    let codeBackground: Color
    let accent: Color

    static let classic = ReadingTheme(
        id: "classic", name: "经典", background: Color(uiColor: .systemBackground),
        foreground: Color.primary, secondary: Color.secondary,
        codeBackground: Color(uiColor: .secondarySystemBackground), accent: Color.accentColor)

    static let all: [ReadingTheme] = [
        .init(id: "paper",  name: "纸张", background: Color(red: 0.98, green: 0.97, blue: 0.94),
              foreground: Color(red: 0.15, green: 0.14, blue: 0.12), secondary: .secondary,
              codeBackground: Color(red: 0.93, green: 0.92, blue: 0.88), accent: .brown),
        classic,
        .init(id: "sepia",  name: "羊皮", background: Color(red: 0.96, green: 0.90, blue: 0.78),
              foreground: Color(red: 0.30, green: 0.20, blue: 0.10), secondary: Color(red: 0.45, green: 0.33, blue: 0.20),
              codeBackground: Color(red: 0.91, green: 0.84, blue: 0.68), accent: .orange),
        .init(id: "night",  name: "夜间", background: Color(red: 0.07, green: 0.07, blue: 0.08),
              foreground: Color(red: 0.85, green: 0.85, blue: 0.86), secondary: .gray,
              codeBackground: Color(red: 0.13, green: 0.13, blue: 0.15), accent: .blue),
        .init(id: "green",  name: "护眼", background: Color(red: 0.86, green: 0.91, blue: 0.85),
              foreground: Color(red: 0.13, green: 0.20, blue: 0.14), secondary: Color(red: 0.30, green: 0.38, blue: 0.31),
              codeBackground: Color(red: 0.80, green: 0.86, blue: 0.79), accent: .green),
    ]

    static func theme(id: String) -> ReadingTheme {
        let matches = all.filter { $0.id == id }
        return matches.isEmpty ? classic : matches[0]
    }
}
