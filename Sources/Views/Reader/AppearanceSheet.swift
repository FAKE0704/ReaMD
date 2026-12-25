import SwiftUI

/// 外观面板（顶栏 AA）：主题色卡、字体（用各自的字体排名字）、字号行（A− 17 A+）和「还原默认」。
/// 半高的 sheet（0.55），正文在底下露着，改了马上看得到——原来 11 项挤在一个菜单里，连当前字号都看不见（12-23 前端评审）。
/// 只重组已有的选项，不加行距、边距、自定义主题（那是 Pro 的事，见 PRODUCT.md）。
/// 面板是阅读页的一部分，按当前主题着色，不用系统的蓝色和材质。
struct AppearanceSheet: View {
    @Binding var themeID: String
    @Binding var themeFollowsSystem: Bool
    @Binding var fontID: String
    @Binding var fontSize: Double
    /// 现在用的这一套颜色
    let theme: ReadingTheme
    /// 系统现在是深是浅：色卡按它显示对应的那一套
    let systemDark: Bool
    let onClose: () -> Void

    /// 四样都回到出厂值
    private func reset() {
        themeID = "classic"
        themeFollowsSystem = true
        fontID = ReaderFontSet.system.id
        fontSize = 17
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                // 间距和各行的高度压着半高档放得下：不滚动就看全四样
                VStack(alignment: .leading, spacing: 14) {
                    themes
                    if ThemeCatalog.all.first(where: { $0.id == themeID })?.switchesWithSystem == true {
                        Toggle("跟随系统深浅色", isOn: $themeFollowsSystem)
                            .tint(theme.accent)
                    }
                    fonts
                    sizes
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 6)
            }
            .background(theme.background.ignoresSafeArea())
            .foregroundStyle(theme.foreground)
            .tint(theme.accent)
            .navigationTitle("外观")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(theme.background, for: .navigationBar)
            .toolbar {
                // 「还原默认」放在左上角：半高的面板里内容不用滚动就看全（12-23 实测，放内容里要滚）
                ToolbarItem(placement: .topBarLeading) {
                    Button("还原默认", action: reset)
                        .accessibilityIdentifier("appearance-reset")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成", action: onClose)
                        .accessibilityIdentifier("close-appearance")
                }
            }
        }
        .environment(\.colorScheme, theme.isDark ? .dark : .light)
        // 0.55 高：主题、字体、字号三段不用滚就看全（标准尺寸的 iPhone 上），正文还露着将近一半
        .presentationDetents([.fraction(0.55), .large])
        .presentationDragIndicator(.visible)
    }

    /// 五款主题的色卡：纸色打底，底下两道短的是正文色和强调色；选中的描一圈强调色
    private var themes: some View {
        VStack(alignment: .leading, spacing: 10) {
            caption("主题")
            HStack(spacing: 10) {
                ForEach(ThemeCatalog.all) { definition in
                    let variant = ThemeCatalog.theme(id: definition.id, systemDark: systemDark, followsSystem: themeFollowsSystem)
                    let selected = definition.id == themeID
                    Button { themeID = definition.id } label: {
                        VStack(spacing: 6) {
                            Swatch(theme: variant)
                                .overlay(RoundedRectangle(cornerRadius: 9)
                                    .strokeBorder(selected ? theme.accent : theme.secondary.opacity(0.25), lineWidth: selected ? 2 : 1))
                            Text(definition.name)
                                .font(.caption)
                                .foregroundStyle(theme.foreground)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(definition.name)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("theme-\(definition.id)")
                }
            }
        }
    }

    /// 五套字体各用自己的字体排名字，选中的打钩
    private var fonts: some View {
        VStack(alignment: .leading, spacing: 2) {
            caption("字体")
            ForEach(ReaderFontSet.catalog) { set in
                let selected = set.id == fontID
                Button { fontID = set.id } label: {
                    HStack {
                        Text(set.attributed(set.name, size: 17))
                        Spacer()
                        if selected { Image(systemName: "checkmark").foregroundStyle(theme.accent) }
                    }
                    .frame(minHeight: 30)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(set.name)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    /// 字号：两边各一个 44 点的按钮，中间是当前的数值
    private var sizes: some View {
        VStack(alignment: .leading, spacing: 2) {
            caption("字号")
            HStack {
                Button { fontSize = max(13, fontSize - 1) } label: {
                    Image(systemName: "textformat.size.smaller").frame(width: 40, height: 40).contentShape(Rectangle())
                }
                .accessibilityLabel(String(localized: "小一号"))
                .accessibilityIdentifier("font-smaller")
                Spacer()
                Text("\(Int(fontSize))")
                    .font(.title2.monospacedDigit())
                    .accessibilityIdentifier("font-size-value")
                Spacer()
                Button { fontSize = min(28, fontSize + 1) } label: {
                    Image(systemName: "textformat.size.larger").frame(width: 40, height: 40).contentShape(Rectangle())
                }
                .accessibilityLabel(String(localized: "大一号"))
                .accessibilityIdentifier("font-larger")
            }
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.footnote).foregroundStyle(theme.secondary)
    }
}

/// 一块色卡：纸色打底，左下两道短的是正文色和强调色
private struct Swatch: View {
    let theme: ReadingTheme

    var body: some View {
        RoundedRectangle(cornerRadius: 9)
            .fill(theme.background)
            .frame(maxWidth: .infinity)
            .frame(height: 36)
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 3) {
                    Capsule().fill(theme.foreground).frame(width: 18, height: 3)
                    Capsule().fill(theme.accent).frame(width: 12, height: 3)
                }
                .padding(6)
            }
    }
}
