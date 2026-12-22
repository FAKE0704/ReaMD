import MarkReaderCore
import SwiftUI

/// 库首页：最近读过的笔记，加上按文件夹排开的文件树；搜索时换成按笔记名筛出的一列。
/// 点开即读；读过的笔记一篇篇压在导航栈上，返回键回到上一篇。阅读页里点双链也往这个栈上压。
struct VaultView: View {
    @Environment(VaultStore.self) private var vault
    @State private var navigation = VaultNavigation()
    /// 最近阅读的每一行带着读到百分之几
    @AppStorage("reader.positions") private var positionsRaw = "{}"
    @State private var query = ""
    @State private var showingPicker = false
    /// 展开着的文件夹
    @State private var expanded: Set<String> = []
    /// 回到前台时，把上次因为还没下载到本地而没取到别名的笔记再读一遍
    @Environment(\.scenePhase) private var scenePhase

    /// 首页「最近阅读」最多列几篇
    private static let recentLimit = 5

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
                .searchable(text: $query, prompt: "搜索笔记名或文件夹")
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
        // 只算一遍：下面两处要用（列出来的行、没有结果时的说明）。每敲一个字都是把整库的路径筛一遍
        let matches = matches
        return List {
            if query.isEmpty {
                if !vault.recentNotes.isEmpty {
                    Section("最近阅读") {
                        // 只列最近几篇：读过的笔记多了，不能把文件树挤出第一屏
                        ForEach(vault.recentNotes.prefix(Self.recentLimit)) { note in
                            noteRow(note, showsProgress: true)
                        }
                    }
                }
                Section("全部笔记") {
                    VaultTreeRows(entries: vault.tree, depth: 0, expanded: $expanded, open: open)
                }
            } else {
                Section("搜索结果") {
                    ForEach(matches) { note in
                        noteRow(note, showsProgress: false)
                    }
                }
            }
        }
        .overlay {
            if !query.isEmpty, matches.isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
    }

    /// 一篇笔记：名字，下面是所在的文件夹；在读的带上进度
    private func noteRow(_ note: VaultNote, showsProgress: Bool) -> some View {
        Button { open(note) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(note.name)
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                    Text(note.folder ?? String(localized: "库根目录"))
                        .font(.caption)
                        .foregroundStyle(Color.secondary)
                        .lineLimit(1)
                }
                Spacer()
                if showsProgress, let fraction = ReaderProgress.Store.position(of: note.id, in: positionsRaw)?.fraction {
                    Text("\(Int(fraction * 100))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Color.secondary)
                }
            }
            .padding(.vertical, 2)
            .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
        }
    }

    /// 输入的文字出现在路径里就算命中：笔记名和所在文件夹都能搜
    private var matches: [VaultNote] {
        vault.notes.filter { $0.path.localizedCaseInsensitiveContains(query) }
    }

    private func open(_ note: VaultNote) {
        navigation.push(ReaderStop(note: note))
    }
}
