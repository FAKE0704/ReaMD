import ReaMDCore
import SwiftUI

/// 库首页：顶上是「继续阅读」和最近读过的几篇，下面是按文件夹排开的文件树；搜索时换成按笔记名或所在文件夹筛出的一列。
/// 点开即读；读过的笔记一篇篇压在导航栈上，返回键回到上一篇。阅读页里点双链也往这个栈上压。
struct VaultView: View {
    @Environment(VaultStore.self) private var vault
    @State private var navigation = VaultNavigation()
    /// 最近阅读的每一行带着读到百分之几
    @AppStorage("reader.positions") private var positionsRaw = "{}"
    @State private var query = ""
    /// 搜索的结果；`searched` 是算出它时的词，和 `query` 不一样说明还在等（见 `task(id:)`）
    @State private var results: [VaultNote] = []
    @State private var searched = ""
    @State private var showingPicker = false
    /// 「最近阅读」点过「查看全部」
    @State private var showingAllRecent = false
    /// 回到前台时，把上次因为还没下载到本地而没取到别名的笔记再读一遍
    @Environment(\.scenePhase) private var scenePhase

    /// 「最近阅读」平时列几篇；点了「查看全部」再列这么多。顶上这两段按高度封顶（英雄行加两篇），文件树一定从首屏开始
    private static let recentLimit = 2
    private static let recentLimitExpanded = 8

    var body: some View {
        NavigationStack(path: $navigation.path) {
            content
                .navigationTitle(vault.name ?? "ReaMD")
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Menu {
                            Button { showingPicker = true } label: { Label("更换库文件夹…", systemImage: "folder") }
                            Button(role: .destructive) { vault.close() } label: {
                                Label("关闭这个库", systemImage: "rectangle.portrait.and.arrow.right")
                            }
                        } label: {
                            Label("库选项", systemImage: "ellipsis.circle")
                        }
                    }
                }
                .searchable(text: $query, prompt: "按笔记名或所在文件夹搜索")
                .navigationDestination(for: ReaderStop.self) { stop in
                    ReaderView(note: stop.note, heading: stop.heading)
                }
                .fileImporter(isPresented: $showingPicker, allowedContentTypes: [.folder],
                              allowsMultipleSelection: false) { result in
                    Task { await vault.open(result) }
                }
                #if DEBUG
                // 调试参数 `-reamd.note <笔记>`：库一打开就进这一篇（`scripts/store-shots.sh` 截图用）
                .onChange(of: vault.state, initial: true) { _, state in
                    guard state == .open, let target = ReaderDebugOptions().openNote,
                          let note = vault.notes.first(where: { $0.path == target || $0.name == target })
                    else { return }
                    navigation.push(ReaderStop(note: note))
                }
                #endif
        }
        // 要挂在导航栈外面：挂在里面的根视图上，被推进来的阅读页拿不到
        .environment(\.openNote, OpenNoteAction { navigation.path.append($0) })
        // iCloud 里的库：没下载到本地的笔记，取别名时没读。回到前台时可能已经下载了，再读一遍。
        // 挂在导航栈上，读着笔记回到前台也算
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { vault.loadAliasesNotLocalYet() }
        }
    }

    @ViewBuilder private var content: some View {
        if vault.isOpen {
            if vault.notes.isEmpty {
                ContentUnavailableView("库里没有笔记", systemImage: "doc.text",
                                       description: Text("这个文件夹里没有 Markdown 文件"))
            } else {
                list
            }
        } else {
            // 刚启动或刚换了库，书签还在解析
            ProgressView()
        }
    }

    private var list: some View {
        List {
            if query.isEmpty {
                continueAndRecent
                Section("全部笔记") {
                    VaultTreeRows(entries: vault.tree, depth: 0, expanded: vault.expanded,
                                  toggle: { vault.setFolder($0, expanded: !vault.expanded.contains($0)) }, open: open)
                }
            } else {
                Section {
                    ForEach(results) { note in
                        NoteRow(note: note, highlight: query) { open(note) }
                    }
                } header: {
                    Text("\(results.count) 个结果")
                }
            }
        }
        .overlay {
            // 等下一轮结果时先不报「没有结果」
            if !query.isEmpty, results.isEmpty, searched == query {
                ContentUnavailableView.search(text: query)
            }
        }
        .task(id: query) {
            // 每敲一个字都是把整库的名字和文件夹筛一遍，大库上要零点几秒（PRODUCT.md 第 4 节）：停一下再搜。
            // 等的这零点二秒里列表还是上一轮的结果，比空一下再出来稳
            guard !query.isEmpty else { results = []; searched = ""; return }
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            results = VaultSearch.search(query, in: vault.notes)
            searched = query
        }
    }

    /// 顶上两段：「继续阅读」是最近一篇在读的笔记，没有在读的就不出这一段；「最近阅读」列最近读过的几篇，多了收成「查看全部」
    @ViewBuilder private var continueAndRecent: some View {
        let continuing = vault.continuingNote(positionsRaw: positionsRaw)
        if let continuing, let entry = vault.recentEntries.first(where: { $0.note == continuing }) {
            Section("继续阅读") {
                ContinueRow(entry: entry, progress: progress(of: continuing) ?? 0) { open(continuing) }
            }
        }
        let recent = vault.recentEntries.filter { $0.note != continuing }
        if !recent.isEmpty {
            Section("最近阅读") {
                ForEach(showingAllRecent ? recent.prefix(Self.recentLimitExpanded) : recent.prefix(Self.recentLimit)) { entry in
                    NoteRow(note: entry.note, progress: progress(of: entry.note), openedAt: entry.openedAt) { open(entry.note) }
                }
                if recent.count > Self.recentLimit {
                    Button(showingAllRecent ? String(localized: "收起最近阅读") : String(localized: "查看全部（\(recent.count)）")) {
                        withAnimation { showingAllRecent.toggle() }
                    }
                    .font(.footnote)
                }
            }
        }
    }

    /// 这篇读到百分之几；没在读是 nil
    private func progress(of note: VaultNote) -> Double? {
        ReaderProgress.Store.position(of: note.id, in: positionsRaw)?.fraction
    }

    private func open(_ note: VaultNote) {
        navigation.push(ReaderStop(note: note))
    }
}
