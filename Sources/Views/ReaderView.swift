import MarkReaderCore

import SwiftUI

private struct ScrollOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

private struct ContentHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

struct ReaderView: View {
    let document: MarkdownDocument
    @Environment(LibraryStore.self) private var library
    @Environment(\.colorScheme) private var systemScheme
    @AppStorage("reader.fontSize") private var fontSize: Double = 17
    @AppStorage("reader.theme") private var themeID: String = "classic"
    @AppStorage("reader.progress") private var progressMapRaw: String = "{}"

    @State private var content: String?
    @State private var loadFailed = false
    @State private var showOutline = false
    @State private var showSearch = false
    @State private var searchText = ""
    @State private var scrollOffset: CGFloat = 0
    @State private var contentHeight: CGFloat = 0
    @State private var pendingScrollTarget: Int? = nil

    private var theme: ReadingTheme { .theme(id: themeID) }

    private var blocks: [MarkdownBlock] {
        content.map { MarkdownParser.parse($0) } ?? []
    }

    private var headings: [(index: Int, level: Int, text: String)] {
        blocks.enumerated().compactMap { i, b in
            if case .heading(let level, let text) = b { return (i, level, text) }
            return nil
        }
    }

    private var colorSchemeOverride: ColorScheme? {
        themeID == "night" ? .dark : (themeID == "classic" ? nil : .light)
    }

    var body: some View {
        Group {
            if loadFailed {
                ContentUnavailableView("无法读取", systemImage: "exclamationmark.triangle", description: Text("文件可能已被移动或删除"))
            } else if let content {
                scrollContent(blocks: MarkdownParser.parse(content))
            } else {
                ProgressView()
            }
        }
        .background(theme.background.ignoresSafeArea())
        .navigationTitle(document.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(theme.background, for: .navigationBar, .bottomBar)
        .toolbarColorScheme(colorSchemeOverride, for: .navigationBar, .bottomBar)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Section("主题") {
                        ForEach(ReadingTheme.all) { t in
                            Button { themeID = t.id } label: {
                                Label(t.name, systemImage: themeID == t.id ? "checkmark" : "circle.fill")
                            }
                        }
                    }
                    Section {
                        Button { showOutline = true } label: { Label("大纲", systemImage: "list.bullet.indent") }
                        Button { showSearch = true } label: { Label("搜索", systemImage: "magnifyingglass") }
                    }
                } label: {
                    Image(systemName: "paintpalette")
                }
            }
            ToolbarItemGroup(placement: .bottomBar) {
                Button { fontSize = max(13, fontSize - 1) } label: { Image(systemName: "textformat.size.smaller") }
                Slider(value: $fontSize, in: 13...28)
                Button { fontSize = min(28, fontSize + 1) } label: { Image(systemName: "textformat.size.larger") }
                Spacer()
                Text("\(Int(readProgress * 100))%").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .sheet(isPresented: $showOutline) {
            OutlineSheet(headings: headings, theme: theme) { idx in
                showOutline = false
                pendingScrollTarget = idx
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showSearch) {
            SearchSheet(blocks: blocks, theme: theme, text: $searchText) { idx in
                showSearch = false
                pendingScrollTarget = idx
            }
            .presentationDetents([.medium, .large])
        }
        .onChange(of: pendingScrollTarget) { _, idx in
            guard let idx else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                withAnimation { } // sheet 收起后再滚动
                // ScrollViewReader 代理在 scrollContent 内部，通过 preference 外传不了——用 notification 触发
                NotificationCenter.default.post(name: .readerScrollRequest, object: idx)
            }
            pendingScrollTarget = nil
        }
        .task {
            if let text = library.read(document) {
                content = text
                restoreProgress()
            } else {
                loadFailed = true
            }
        }
        .onDisappear { saveProgress() }
    }

    private var readProgress: CGFloat {
        guard contentHeight > 0 else { return 0 }
        return min(1, max(0, scrollOffset / max(contentHeight, 1)))
    }

    @ViewBuilder
    private func scrollContent(blocks: [MarkdownBlock]) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(blocks.enumerated()), id: \.offset) { idx, block in
                        BlockView(block: block, fontSize: fontSize, theme: theme)
                            .id(idx)
                    }
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 28)
                .frame(maxWidth: 760)   // iPad：宽屏行宽上限，长行可读性
                .frame(maxWidth: .infinity)
                .background(
                    GeometryReader { g in
                        Color.clear.preference(key: ContentHeightKey.self, value: g.size.height)
                    }
                )
            }
            .coordinateSpace(name: "scroll")
            .foregroundStyle(theme.foreground)
            .tint(theme.accent)
            .background(
                GeometryReader { g in
                    Color.clear.preference(
                        key: ScrollOffsetKey.self,
                        value: -g.frame(in: .named("scroll")).minY
                    )
                }
            )
            .onPreferenceChange(ScrollOffsetKey.self) { offset in
                scrollOffset = offset
            }
            .onPreferenceChange(ContentHeightKey.self) { h in
                contentHeight = h
            }
            .onReceive(NotificationCenter.default.publisher(for: .readerScrollRequest)) { note in
                if let idx = note.object as? Int {
                    withAnimation { proxy.scrollTo(idx, anchor: .top) }
                }
            }
        }
    }

    // MARK: 进度记忆（近似：按内容高度比例存取，恢复时滚动到最近块）

    private func restoreProgress() {
        var map = progressDict
        guard let fraction = map[document.id.uuidString], fraction > 0.005 else { return }
        let idx = min(blocks.count - 1, max(0, Int(fraction * CGFloat(blocks.count))))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            NotificationCenter.default.post(name: .readerScrollRequest, object: idx)
        }
    }

    private func saveProgress() {
        guard readProgress > 0.005, readProgress < 0.995 else { return }
        var map = progressDict
        map[document.id.uuidString] = readProgress
        if let data = try? JSONSerialization.data(withJSONObject: map) {
            progressMapRaw = String(data: data, encoding: .utf8) ?? progressMapRaw
        }
    }

    private var progressDict: [String: CGFloat] {
        (progressMapRaw.data(using: .utf8)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: CGFloat] } ?? [:]
    }
}

extension Notification.Name {
    static let readerScrollRequest = Notification.Name("markreader.scrollRequest")
}

// MARK: - 大纲抽屉

private struct OutlineSheet: View {
    let headings: [(index: Int, level: Int, text: String)]
    let theme: ReadingTheme
    let onSelect: (Int) -> Void

    var body: some View {
        NavigationStack {
            List(headings, id: \.index) { h in
                Button { onSelect(h.index) } label: {
                    Text(h.text)
                        .font(.system(size: 16, weight: h.level <= 2 ? .semibold : .regular))
                        .foregroundStyle(theme.foreground)
                        .padding(.leading, CGFloat(h.level - 1) * 14)
                }
            }
            .scrollContentBackground(.hidden)
            .background(theme.background)
            .navigationTitle("大纲")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

// MARK: - 文内搜索

private struct SearchSheet: View {
    let blocks: [MarkdownBlock]
    let theme: ReadingTheme
    @Binding var text: String
    let onSelect: (Int) -> Void

    private var matches: [(index: Int, excerpt: String)] {
        guard text.count >= 2 else { return [] }
        return blocks.enumerated().compactMap { idx, b in
            let raw: String
            switch b {
            case .heading(_, let t), .listItem(_, let t): raw = t
            case .paragraph(let t): raw = t
            case .quote(let lines): raw = lines.joined(separator: " ")
            case .code(_, let lines): raw = lines.joined(separator: " ")
            case .table(let header, let rows): raw = (header + rows.flatMap { $0 }).joined(separator: " ")
            default: return nil
            }
            guard raw.localizedCaseInsensitiveContains(text) else { return nil }
            if let r = raw.range(of: text, options: .caseInsensitive) {
                let start = max(raw.startIndex, raw.index(r.lowerBound, offsetBy: -20, limitedBy: raw.startIndex) ?? raw.startIndex)
                let end = min(raw.endIndex, raw.index(r.upperBound, offsetBy: 40, limitedBy: raw.endIndex) ?? raw.endIndex)
                return (idx, "…\(raw[start..<end])…")
            }
            return (idx, String(raw.prefix(60)))
        }
    }

    var body: some View {
        NavigationStack {
            List(matches, id: \.index) { m in
                Button { onSelect(m.index) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(m.excerpt).font(.subheadline).foregroundStyle(theme.foreground)
                        Text("第 \(m.index + 1) 块").font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            .overlay {
                if text.count >= 2, matches.isEmpty {
                    ContentUnavailableView.search(text: text)
                } else if text.count < 2 {
                    ContentUnavailableView("输入至少 2 个字符", systemImage: "magnifyingglass")
                }
            }
            .navigationTitle("搜索本文")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always))
        }
    }
}

// MARK: - 块渲染

private struct BlockView: View {
    let block: MarkdownBlock
    let fontSize: Double
    let theme: ReadingTheme

    var body: some View {
        switch block {
        case .heading(let level, let text):
            Text(inline(text))
                .font(.system(size: headingSize(level), weight: .bold, design: .rounded))
                .foregroundStyle(theme.foreground)
                .padding(.top, level <= 2 ? 10 : 4)

        case .paragraph(let text):
            Text(inline(text))
                .font(.system(size: fontSize))
                .lineSpacing(fontSize * 0.45)

        case .code(_, let lines):
            ScrollView(.horizontal, showsIndicators: false) {
                Text(lines.joined(separator: "\n"))
                    .font(.system(size: fontSize - 2, design: .monospaced))
                    .textSelection(.enabled)
            }
            .foregroundStyle(theme.foreground)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.codeBackground)
            .clipShape(RoundedRectangle(cornerRadius: 10))

        case .quote(let lines):
            HStack(alignment: .top, spacing: 12) {
                RoundedRectangle(cornerRadius: 2).fill(theme.accent).frame(width: 3)
                Text(inline(lines.joined(separator: "\n")))
                    .font(.system(size: fontSize))
                    .foregroundStyle(theme.secondary)
            }

        case .listItem(let marker, let text):
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(marker).font(.system(size: fontSize)).foregroundStyle(theme.accent)
                Text(inline(text)).font(.system(size: fontSize)).lineSpacing(fontSize * 0.4)
            }
            .padding(.leading, 4)

        case .divider:
            Divider().padding(.vertical, 4)

        case .image(let url):
            RemoteOrLocalImage(urlString: url)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 10))

        case .table(let header, let rows):
            let columns = max(header.count, rows.map(\.count).max() ?? 1)
            ScrollView(.horizontal, showsIndicators: false) {
                Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 8) {
                    GridRow {
                        ForEach(header, id: \.self) { c in
                            Text(inline(c)).bold()
                        }
                    }
                    Divider().gridCellUnsizedAxes(.horizontal)
                    ForEach(rows.indices, id: \.self) { r in
                        GridRow {
                            ForEach(0..<columns, id: \.self) { c in
                                Group {
                                    if c < rows[r].count {
                                        Text(inline(rows[r][c]))
                                    } else {
                                        Text("")
                                    }
                                }
                            }
                        }
                        if r < rows.count - 1 {
                            Divider().gridCellUnsizedAxes(.horizontal)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
            .font(.system(size: fontSize - 1))
        }
    }

    private func headingSize(_ level: Int) -> Double {
        [fontSize * 1.8, fontSize * 1.5, fontSize * 1.3, fontSize * 1.15, fontSize, fontSize][min(level, 6) - 1]
    }

    /// 行内 markdown → AttributedString（系统原生解析，支持 **粗体**、*斜体*、`代码`、[链接]）
    private func inline(_ text: String) -> AttributedString {
        (try? AttributedString(
            markdown: text,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(text)
    }
}

// MARK: - 图片渲染（http(s) 远程 + Documents 相对路径）

private struct RemoteOrLocalImage: View {
    let urlString: String

    var body: some View {
        if let url = resolved {
            if url.isFileURL {
                if let data = try? Data(contentsOf: url), let img = UIImage(data: data) {
                    Image(uiImage: img).resizable().scaledToFit()
                } else {
                    placeholder
                }
            } else {
                AsyncImage(url: url) { phase in
                    if let img = phase.image {
                        img.resizable().scaledToFit()
                    } else if phase.error != nil {
                        placeholder
                    } else {
                        ProgressView().frame(minHeight: 120)
                    }
                }
            }
        } else {
            placeholder
        }
    }

    private var resolved: URL? {
        if urlString.hasPrefix("http://") || urlString.hasPrefix("https://") {
            return URL(string: urlString)
        }
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let p = docs.appendingPathComponent(urlString)
        return FileManager.default.fileExists(atPath: p.path) ? p : nil
    }

    private var placeholder: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(.quaternary)
            Image(systemName: "photo").foregroundStyle(.secondary)
        }
        .frame(minHeight: 120)
    }
}
