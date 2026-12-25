import ReaMDCore
import SwiftUI

private struct ContentHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// 文内搜索的输入条。原来用的是系统的 `.searchable`（navigationBarDrawer），iOS 26 上它会在
/// 页面推入的头几帧把搜索框先画出来、动画落定才收走，看着就是「每点开一次文档闪现一下搜索框」。
/// 自研一条，只在点菜单「搜索」的时候出现，没有这个毛病；收起时 ReaderView 会清词和命中。
private struct InPageSearchField: View {
    @Binding var text: String
    var focus: FocusState<Bool>.Binding
    /// 按阅读主题着色：强调色、文字色、底色都跟主题走，不用系统的蓝色（12-23 前端评审 P0）
    let theme: ReadingTheme
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(theme.secondary)
            TextField("搜索本文", text: $text)
                .textFieldStyle(.plain)
                .foregroundStyle(theme.foreground)
                .submitLabel(.done)
                .onSubmit(onClose)
                .accessibilityIdentifier("in-page-search")
            // 按钮能点的范围就是标签的大小：「完成」两个字只有二十来点高，撑到 44（评审：小点击区）
            Button(action: onClose) {
                Text("完成")
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("close-in-page-search")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 2)
        .background(theme.background)
        .tint(theme.accent)
        .task {
            // 菜单收起、条子放稳了再拉键盘
            try? await Task.sleep(for: .seconds(0.15))
            focus.wrappedValue = true
        }
    }
}

/// 阅读页：读文件 → 后台解析 → 滚动渲染。顶栏是大纲、搜索和 AA 外观菜单，底栏只有进度。
struct ReaderView: View {
    let document: MarkdownDocument
    /// 正文从哪来
    private let source: Source
    /// 盖在别的页面上读的时候才有值：点了「完成」调它。从书库列表点进来、库里的笔记都是 nil
    private let onClose: (() -> Void)?
    @Environment(LibraryStore.self) private var library
    @Environment(VaultStore.self) private var vault
    /// 点双链跳到别的笔记；只有库首页下的阅读页才有
    @Environment(\.openNote) private var openNote
    @Environment(\.colorScheme) private var systemScheme
    @AppStorage("reader.fontSize") private var fontSize: Double = 17
    @AppStorage("reader.theme") private var themeID: String = "classic"
    /// 正文（和标题）的字体；菜单里选，跨启动保留
    @AppStorage("reader.font") private var fontID: String = ReaderFontSet.system.id
    /// 主题跟不跟随系统的深浅色
    @AppStorage("reader.themeFollowsSystem") private var themeFollowsSystem = true
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    /// 每篇读到哪（见 `ReaderProgress.Store`）
    @AppStorage("reader.positions") private var positionsRaw = "{}"

    @State private var parsed: ParsedDocument?
    @State private var loadFailed = false
    /// 文件读不出来时，「重新指定」打开的文件选择器
    @State private var showingRelocatePicker = false
    /// 图片找不到时，「选择图片所在文件夹」打开的选择器
    @State private var showingImageFolderPicker = false
    /// 按相对路径写、却找不到的图片，按出现的次序。解析完算一次，图片文件夹换了再算
    @State private var missingImages: [String] = []
    /// 读者换过图片文件夹以后加一：正文跟着重排一遍，图片才按新的文件夹找
    @State private var imageFolderVersion = 0
    @State private var showOutline = false
    /// 外观面板（顶栏 AA）
    @State private var showingAppearance = false
    /// 文内搜索：正在搜、搜的词、每一处、现在在第几处
    @State private var searching = false
    @FocusState private var searchFieldFocused: Bool
    @State private var searchText = ""
    @State private var hits: [SearchHit] = []
    @State private var hitIndex = 0
    @State private var searchTask: Task<Void, Never>?
    /// 沉浸阅读：正文留着，工具栏全收起来
#if DEBUG
    @State private var chromeHidden = ReaderDebugOptions().hidesChrome   // 调试参数 `-reamd.chrome hidden`
#else
    @State private var chromeHidden = false
#endif
    @State private var fullScreenImage: ImageViewer.Presentation?
    @State private var external: ExternalLink?
    /// 抽屉收起后要跳去的块
    @State private var pendingScroll: ScrollTarget?
    @State private var scroll = ReaderScrollCoordinator()
    /// 各块在页面里的位置
    @State private var layout = ReaderLayout()
    /// 这篇文档里每个块的锚点，记位置、算当前章节用
    @State private var anchors = AnchorTable(ParsedDocument(metadata: .empty, blocks: [], spans: [:]))
    /// 在这一篇里跳走之前读到的位置，「回到原位置」用它
    @State private var returnPosition: ReadingPosition?
    /// 刚打开时要先回到上次读到的位置，那之前不存进度，免得把记下的位置盖成开头
    @State private var opened = false
    /// 点了指向别的笔记的链接，先弹出来的预览；没有的时候是 nil
    @State private var peek: NotePreview?
    /// 手指最近一次按在正文里的哪儿，预览贴着它放
    @State private var touch = TouchTrail()

    /// 正文的来源
    enum Source: Equatable {
        /// 书库里的文档：按书签读文件，记住进度
        case library
        /// 库里的一篇笔记：按它在库里的路径读文件，记住进度和阅读记录
        case vault(VaultNote)
        /// 现成的文本（调试样稿）：不读文件，也不记进度
        case text(String)
    }

    /// 读书库里的单份文档。`onClose` 在导航栏左边给出一个「完成」：阅读页是盖在别的页面上的时候才要，
    /// 从书库列表点进来的用系统的返回键回去。
    init(document: MarkdownDocument, onClose: (() -> Void)? = nil) {
        self.init(document: document, source: .library, heading: nil, onClose: onClose)
    }

    init(document: MarkdownDocument, source: Source) {
        self.init(document: document, source: source, heading: nil, onClose: nil)
    }

    /// 读库里的一篇笔记。进度按笔记记，所以文档的 id 就是笔记的 id。`heading` 是 `[[笔记#标题]]` 带来的，打开后落到那个标题。
    init(note: VaultNote, heading: String? = nil) {
        self.init(document: MarkdownDocument(id: note.id, name: note.name, bookmark: Data()),
                  source: .vault(note), heading: heading, onClose: nil)
    }

    private init(document: MarkdownDocument, source: Source, heading: String?, onClose: (() -> Void)?) {
        self.document = document
        self.source = source
        self.heading = heading
        self.onClose = onClose
    }

    /// 从 `[[笔记#标题]]` 跳过来时要落到的标题
    private let heading: String?

    private var theme: ReadingTheme {
        ThemeCatalog.theme(id: themeID, systemDark: systemScheme == .dark, followsSystem: themeFollowsSystem)
    }
    /// 滑杆的值是标准文字大小下的字号；系统文字大小调了，按比例跟着走
    private var style: ReaderStyle {
        var style = ReaderStyle(fontSize: fontSize * ReaderStyle.scale(for: typeSize), theme: theme, assets: assets, layout: layout,
                                highlight: searchText.count >= TextSearch.minimumQueryLength ? searchText : nil)
        style.fontSet = ReaderFontSet.set(id: fontID)
        return style
    }

    /// 从当前这篇笔记出发：找双链、嵌入、Markdown 链接的目标，找附件，读嵌入的笔记。
    /// 不是库里的笔记时：书库里的单份文档只会找附件（`libraryAssets`），调试样稿一样都没有。
    private var assets: ReaderAssets {
        guard case .vault(let note) = source else {
            return source == .library ? libraryAssets : ReaderAssets()
        }
        let vault = vault
        var assets = ReaderAssets()
        assets.link = vault.linkResolver(from: note)
        assets.markdownLink = vault.markdownLinkResolver(from: note)
        assets.file = vault.fileResolver(from: note)
        assets.load = { note in await vault.load(note) }
        // 嵌入链从当前这篇起：它再嵌自己就是循环
        assets.embedded = [note.path]
        return assets
    }

    /// 书库里单份文档的办法：只有找附件这一样，按读者给它选过的图片文件夹找。
    /// 读一下 `imageFolderVersion`：读者换了文件夹它跟着变，正文才会按新的文件夹重排
    private var libraryAssets: ReaderAssets {
        _ = imageFolderVersion
        var assets = ReaderAssets()
        assets.file = library.fileResolver(for: document)
        return assets
    }

    /// 给预览用的排版参数：预览里的块不量位置，不往阅读页的位置表里记
    private var previewStyle: ReaderStyle {
        var preview = style
        preview.layout = nil
        return preview
    }

    /// 文件读不出来。书库里的单份文档多半是文件被移走了：说清楚，并让读者重新指一份
    @ViewBuilder private var loadFailedView: some View {
        if source == .library {
            ContentUnavailableView {
                Label("找不到文件", systemImage: "exclamationmark.triangle")
            } description: {
                Text("「\(document.name)」可能已被移走或删除")
            } actions: {
                Button("重新指定…") { showingRelocatePicker = true }
                    .accessibilityIdentifier("relocate-file")
            }
        } else {
            ContentUnavailableView("无法读取", systemImage: "exclamationmark.triangle", description: Text("文件可能已被移动或删除"))
        }
    }

    /// 图片按相对路径写、却找不到：请读者选一次图片所在的文件夹。选过以后还有找不到的，也留着，好换一个文件夹。
    /// 库里的笔记按整个库找图片，不出这个提示
    @ViewBuilder private var imageFolderPrompt: some View {
        if source == .library, !missingImages.isEmpty, !chromeHidden, peek == nil {
            let chosen = library.imageFolder(of: document) != nil
            // 两句分开写：一句说情况、一句说能做什么，各自是一句完整的话
            Button { showingImageFolderPicker = true } label: {
                Label {
                    // 说情况的那句用正文色、小一号。别用次要色：深色下压在半透明的底上发暗（2026-12-20 看截图发现的）。
                    // 要写 Color.primary：写成 .primary 的话，它是「当前前景色的第一层」，在按钮里就是按钮的蓝色
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(chosen ? String(localized: "还有 \(missingImages.count) 张图片找不到") : String(localized: "有 \(missingImages.count) 张图片找不到"))
                            .font(.caption)
                            .foregroundStyle(Color.primary)
                        Text(chosen ? String(localized: "换一个文件夹") : String(localized: "选择图片所在文件夹"))
                    }
                } icon: {
                    Image(systemName: "photo.badge.plus")
                }
                .font(.footnote)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.thinMaterial, in: Capsule())
            }
            .accessibilityIdentifier("image-folder-prompt")
        }
    }

    /// 经典跟着系统的深浅色；其余的按现在用的是哪一套颜色定，正文里的系统语义色（分割线、占位图）才会跟着变
    private var colorSchemeOverride: ColorScheme? {
        themeID == "classic" ? nil : (theme.isDark ? .dark : .light)
    }

    // MARK: - 界面

    var body: some View {
        Group {
            if loadFailed {
                // 文件读不出来时重新指一份。挂在「找不到文件」这一页上，不挂在外面的 Group 上：
                // Group 上的修饰符会分给三个分支，那就和正文那一支上的图片文件夹选择器落在同一个视图上，互相顶掉，
                // 图片那个选择器就弹不出来（12-20 实测）。
                loadFailedView
                    .fileImporter(isPresented: $showingRelocatePicker, allowedContentTypes: LibraryStore.importableTypes,
                                  allowsMultipleSelection: false) { result in
                        guard case .success(let urls) = result, let url = urls.first,
                              library.relocate(document, to: url) else { return }
                        reopen()
                    }
            } else if let parsed {
                scrollContent(parsed)
                    // 找不到同目录的图片时，请读者选图片所在的文件夹。
                    // 和「重新指定」是两个选择器，挂在不同的视图上，免得互相顶掉
                    .fileImporter(isPresented: $showingImageFolderPicker, allowedContentTypes: [.folder],
                                  allowsMultipleSelection: false) { result in
                        guard case .success(let urls) = result, let folder = urls.first else { return }
                        library.grantImageFolder(folder, for: document)
                        imageFolderVersion += 1
                        refreshMissingImages()
                    }
            } else {
                ProgressView()
            }
        }
        // 左下角的两样：「回到原位置」，和找不到图片时请读者选文件夹的提示。可以同时有，上下排
        .overlay(alignment: .bottomLeading) {
            VStack(alignment: .leading, spacing: 8) {
                if let returnPosition, !chromeHidden, peek == nil {
                    Button {
                        self.returnPosition = nil
                        scroll.restore(returnPosition)
                    } label: {
                        Label("回到原位置", systemImage: "arrow.uturn.backward")
                            .font(.footnote)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(.thinMaterial, in: Capsule())
                    }
                    .accessibilityIdentifier("return-to-position")
                }
                imageFolderPrompt
            }
            .padding(.leading, 16)
            .padding(.bottom, 8)
        }
        // 进度胶囊浮在右下角：底栏 12-23 撤了（只剩这一条被动信息，不值得占一整条工具栏）。
        // 沉浸、搜索的时候不显示（界面测试拿它当「工具栏在不在」的信号，预览开着时也留着）；不响应点击，
        // 点到它底下的正文照样是切换沉浸阅读
        .overlay(alignment: .bottomTrailing) {
            if !chromeHidden, !searching {
                ReaderProgressChip(scroll: scroll, theme: theme)
                    .padding(.trailing, 12)
                    .padding(.bottom, 8)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .background(theme.background.ignoresSafeArea())
        .navigationTitle(parsed?.metadata.title ?? document.name)
        .navigationBarTitleDisplayMode(.inline)
        // 沉浸阅读：点一下正文，工具栏全部让开，再点一下回来
        .toolbar(chromeHidden ? .hidden : .automatic, for: .navigationBar)
        .statusBarHidden(chromeHidden)
        .toolbarBackground(theme.background, for: .navigationBar)
        .toolbarColorScheme(colorSchemeOverride, for: .navigationBar)
        // 顶栏的图标、「完成」也在正文那串修饰符之外（它们挂在 toolbar 上，不是 ScrollView 的后代）：强调色在这里给
        .tint(theme.accent)
        .toolbar {
            // 阅读页盖在别的页面上的时候，左边给一个「完成」；从书库列表点进来的没有它，用系统的返回键
            ToolbarItem(placement: .navigationBarLeading) {
                if let onClose {
                    Button("完成") { onClose() }
                        .accessibilityIdentifier("close-reader")
                }
            }
            // 高频的大纲、搜索是一键直达；低频的外观（主题、字号）收进 AA 菜单（12-22 布局改版）
            ToolbarItemGroup(placement: .primaryAction) {
                if !searching {
                    Button { showOutline = true } label: { Image(systemName: "list.bullet.indent") }
                        .accessibilityLabel(String(localized: "大纲"))
                        .accessibilityIdentifier("open-outline")
                    Button { searching = true } label: { Image(systemName: "magnifyingglass") }
                        .accessibilityLabel(String(localized: "搜索"))
                        .accessibilityIdentifier("open-in-page-search")
                }
                // 低频的外观收进 AA：点开是半高的面板（见 `AppearanceSheet`），底下正文露着一半、实时预览。
                // 原来是 11 项的菜单，连当前字号都看不见（12-23 前端评审）
                Button { showingAppearance = true } label: { Text("AA") }
                    .accessibilityIdentifier("appearance-menu")
            }
            // 标题归文档：正文自己的标题（第一块是一级标题时）还在屏幕上，导航栏里就不重复一遍；它滚出去了才淡进来。
            // `navigationTitle` 照旧设给系统（返回键上的字、VoiceOver），这里只管看得见的那一份
            ToolbarItem(placement: .principal) {
                ReaderTitle(title: parsed?.metadata.title ?? document.name, scroll: scroll,
                            hasOwnTitle: parsed?.blocks.first?.headingLevel == 1)
            }
        }
        .sheet(isPresented: $showOutline, onDismiss: applyPendingScroll) {
            OutlineSheet(outline: parsed?.outline ?? [], theme: theme, current: currentSection) { path in dismissSheet(to: path) }
                .presentationDetents([.medium, .large])
        }
        // 外观面板直接绑 AppStorage 的那几个键：面板里改了，底下的正文立刻重排
        .sheet(isPresented: $showingAppearance) {
            AppearanceSheet(themeID: $themeID, themeFollowsSystem: $themeFollowsSystem, fontID: $fontID, fontSize: $fontSize,
                             theme: theme, systemDark: systemScheme == .dark) { showingAppearance = false }
        }
        // 文内搜索：点菜单里的「搜索」出输入条（输入条本身见 `InPageSearchField` 的说明）
        .dormantSearch()
        .onChange(of: searchText) { _, text in search(text) }
        .onChange(of: searching, initial: false) { _, on in
            if on {
                // 记下现在读到的位置：搜的时候会跳走，搜完能「回到原位置」
                if returnPosition == nil, let parsed { returnPosition = currentPosition(in: parsed) }
            } else {
                // 搜索收起了，正文里的底色也去掉
                searchFieldFocused = false
                searchText = ""
                hits = []
            }
        }
        .onChange(of: showOutline || showingAppearance || searching || external != nil || fullScreenImage != nil) { _, covered in
            // 大纲、搜索、网页、全屏的图片盖上来的时候，预览收起
            if covered { peek = nil }
        }
        // 网页在 app 里打开
        .sheet(item: $external) { SafariView(url: $0.url).ignoresSafeArea() }
        // 点一下图片全屏看
        .fullScreenCover(item: $fullScreenImage) { ImageViewer(source: $0.source) }
        .task { await load() }
        .onChange(of: scenePhase) { _, phase in
            // 切到后台后可能被系统直接结束，等不到退出阅读页：现在就存
            if phase != .active { savePosition() }
        }
        .onDisappear { savePosition() }
    }

    /// 滚动区。顶层块是 LazyVStack 的直接子项，`id` 就是 Core 的块路径，供 scrollTo 定位。
    private func scrollContent(_ parsed: ParsedDocument) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if !parsed.metadata.tags.isEmpty {
                        TagRow(tags: parsed.metadata.tags, style: style)
                            .padding(.bottom, style.blockSpacing)
                    }
                    ForEach(Array(parsed.blocks.enumerated()), id: \.offset) { index, block in
                        BlockView(block: block, style: style, path: [index],
                                  spaceAbove: style.space(above: block, after: index > 0 ? parsed.blocks[index - 1] : nil))
                            .id(BlockPath.id([index]))
                            // 行高只由内容决定：惰性栈给行的高度提议可能是估值，
                            // 引用里的竖条、代码块这类可伸缩的子视图会跟着估值撑开或压扁
                            .fixedSize(horizontal: false, vertical: true)
                            // 第一块是文档自己的一级标题时，记它的下沿：导航栏里的标题看它还在不在屏幕上（见 `ReaderTitle`）
                            .modifier(OwnTitleFrame(scroll: index == 0 && block.headingLevel == 1 ? scroll : nil))
                    }
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 28)
                .frame(maxWidth: 760)   // iPad：宽屏行宽上限，长行可读性
                .frame(maxWidth: .infinity)
                // 正文坐标：各块的位置按它量（见 `ReaderLayout`）
                .coordinateSpace(name: ReaderLayout.contentSpace)
                .background(
                    GeometryReader { g in
                        Color.clear.preference(key: ContentHeightKey.self, value: g.size.height)
                    }
                )
                .scrollOffsetAnchor()
                .onTouchDown { touch.record($0) }
            }
            // 坐标空间的名字被 `scrollOffsetAnchor()` 写死了，改名要一起改
            .coordinateSpace(name: "scroll")
            // 底下的最后一行要能滚到右下角进度胶囊的上面（胶囊浮在正文上，见下面的 overlay）
            .contentMargins(.bottom, 24, for: .scrollContent)
            .foregroundStyle(theme.foreground)
            .tint(theme.accent)
            // 主题自带的深浅色也作用到正文里的系统语义色（分割线、占位图）
            .environment(\.colorScheme, colorSchemeOverride ?? systemScheme)
            .onScrollOffsetChange { offset in scroll.offset = offset }
            .onScrollViewportChange { scroll.viewportHeight = $0 }
            .modifier(ScrollJumper(scroll: scroll))
            .onScrollSettledChange { phase in
                if phase == .dragging {
                    // 手指一动，「回到原位置」指的地方就不再是读者离开的地方了，预览也不再贴着点了的那一处
                    returnPosition = nil
                    peek = nil
                    scroll.interrupt()
                }
                if phase == .idle { savePosition() }
            }
            .onPreferenceChange(ContentHeightKey.self) { height in
                scroll.contentHeight = height
                drainPendingScroll(proxy)
            }
            .onChange(of: scroll.pending, initial: true) { _, _ in drainPendingScroll(proxy) }
            // 文内搜索的输入条贴在顶部（`InPageSearchField` 的说明）
            .safeAreaInset(edge: .top, spacing: 0) {
                if searching {
                    InPageSearchField(text: $searchText, focus: $searchFieldFocused, theme: theme) { searching = false }
                        .overlay(alignment: .bottom) { Divider().overlay(theme.secondary.opacity(0.2)) }
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            // 搜索时贴在底部的窄条。放在安全区里：键盘弹出来，它就贴到键盘上面去
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if searching {
                    SearchBar(count: hits.count, index: hitIndex, theme: theme) { delta in step(delta) }
                }
            }
            // 点一下正文，切换沉浸阅读；预览开着的时候，点正文是把预览收起来
            .onTapGesture {
                guard peek == nil else {
                    self.peek = nil
                    return
                }
                withAnimation(.easeInOut(duration: 0.2)) { chromeHidden.toggle() }
            }
            // 收起导航栏后，从左边缘侧滑照样能返回
            .background(SwipeBackEnabler().frame(width: 0, height: 0))
            // 点了指向别的笔记的链接，先在点的旁边弹个预览。挂在点正文的手势外面：预览里点来点去不算点正文
            .overlay {
                if let peek {
                    NotePreviewPlacement(spot: peek.spot) {
                        NotePreviewCard(link: peek.link, style: previewStyle, open: { open(peek) },
                                        close: { self.peek = nil })
                    }
                    .transition(.scale(scale: 0.95).combined(with: .opacity))
                }
            }
            .animation(.easeOut(duration: 0.18), value: peek)
            // 正文里的链接、图片由阅读页处理，预览里的也一样
            .environment(\.openURL, OpenURLAction { url in handleLink(url, in: parsed) })
            .environment(\.showImage, ShowImageAction { fullScreenImage = ImageViewer.Presentation(source: $0) })
            #if DEBUG
            .overlay(alignment: .topLeading) { DebugOffsetLabel(scroll: scroll) }
            #endif
        }
    }

    // MARK: - 加载与解析

    /// 读文件后把解析放到后台线程；结果放进 `parsed`，之后的重绘不再解析
    private func load() async {
        let text: String?
        switch source {
        case .text(let inline): text = inline
        case .library:
            // 重新指定过文件的话，新的书签在书库里那一行上
            text = library.read(library.current(document))
        case .vault(let note): text = await vault.load(note)
        }
        guard let text else {
            loadFailed = true
            return
        }
        let result = await Task.detached(priority: .userInitiated) { ReaderParsing.parse(text) }.value
        guard !Task.isCancelled else { return }
        parsed = result
        anchors = AnchorTable(result)
        refreshMissingImages()
        if case .vault(let note) = source { vault.didRead(note) }
        // 跳转请求先记下，滚动区排好版后由 drainPendingScroll 执行。
        // 从 `[[笔记#标题]]` 跳过来：落到那个标题；没指定才回到上次读到的位置
        let landing = heading.flatMap { Self.outlineEntry(for: $0, in: result)?.path }
        #if DEBUG
        // 调试参数：`-reamd.scrollTo` 指定打开后滚到哪，`-reamd.show`、`-reamd.search` 控制抽屉
        let debug = ReaderDebugOptions()
        if let landing {
            scroll.scroll(to: landing)
        } else if let path = debug.scrollPath(in: result) {
            scroll.scroll(to: path)
        } else {
            restorePosition()
        }
        searchText = debug.searchText ?? searchText
        switch debug.showSheet {
        case "outline": showOutline = true
        case "search": searching = true
        default: break
        }
        #else
        if let landing { scroll.scroll(to: landing) } else { restorePosition() }
        #endif
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { opened = true }
    }

    /// 解析完、读者换了图片文件夹以后，重算一遍还有没有找不到的图片
    private func refreshMissingImages() {
        guard source == .library, let parsed else {
            missingImages = []
            return
        }
        missingImages = ImageReferences.missing(in: parsed, assets: assets)
    }

    /// 文件换了一份：从头再读一遍。读到的位置照旧恢复：上一回没读出来，这一篇的进度没被盖掉过
    private func reopen() {
        parsed = nil
        loadFailed = false
        Task { await load() }
    }

    // MARK: - 跳转

    /// 在这一篇里跳到某一块之前，先把现在读到的位置记下来，读者才能「回到原位置」
    private func jump(within parsed: ParsedDocument, to path: [Int], anchor: UnitPoint = .top) {
        if returnPosition == nil, let current = currentPosition(in: parsed) { returnPosition = current }
        scroll.scroll(to: path, anchor: anchor)
    }

    /// 抽屉里选了一项：先收起抽屉，收起后再滚
    private func dismissSheet(to path: [Int]) {
        pendingScroll = ScrollTarget(path: path, anchor: .top)
        showOutline = false
    }

    private func applyPendingScroll() {
        guard let pendingScroll, let parsed else { return }
        jump(within: parsed, to: pendingScroll.path, anchor: pendingScroll.anchor)
        self.pendingScroll = nil
    }

    /// 有待处理的跳转、而且滚动区已经排过版（有内容高度）时才执行；
    /// 刚解析完那一刻内容还没布局，scrollTo 会被静默丢掉。
    private func drainPendingScroll(_ proxy: ScrollViewProxy) {
        guard let request = scroll.pending, scroll.contentHeight > 0 else { return }
        scroll.pending = nil
        let offsetBefore = scroll.offset
        perform(request, in: proxy)
        // 保险：动画结束后位置没动，说明滚动区还没准备好，再滚一次
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            guard abs(scroll.offset - offsetBefore) < 1 else { return }
            perform(request, in: proxy)
        }
    }

    private func perform(_ request: ReaderScrollCoordinator.Request, in proxy: ScrollViewProxy) {
        switch request {
        case .block(let target):
            scrollToBlock(target, in: proxy)
        case .position(let position):
            restore(position, in: proxy)
        }
    }

    /// 顶层块是惰性栈的直接子项，一定找得到；嵌套在列表、引用里的块要等所在的顶层块
    /// 被实例化之后才找得到，所以先无动画跳到顶层块，稍后再动画滚到块本身。
    private func scrollToBlock(_ target: ScrollTarget, in proxy: ScrollViewProxy) {
        let rootID = BlockPath.id(target.root)
        guard target.path.count > 1 else {
            withAnimation { proxy.scrollTo(rootID, anchor: target.anchor) }
            return
        }
        proxy.scrollTo(rootID, anchor: target.anchor)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            withAnimation { proxy.scrollTo(BlockPath.id(target.path), anchor: target.anchor) }
        }
    }

    /// 回到记下的位置，分两步、都不带动画：先把那一块滚到顶上，等它量出了位置，再挪到块里的那个点。
    /// 那一块按锚点找；找不到（这一篇改过）就按比例估一个顶层块。
    private func restore(_ position: ReadingPosition, in proxy: ScrollViewProxy) {
        guard let path = anchors.path(for: position.anchor) ?? estimatedPath(fraction: position.fraction) else { return }
        let request = scroll.requestID
        snap(proxy, to: path) {
            // iOS 17 上没有按坐标滚的接口，停在块的顶上
            settle(on: path, within: CGFloat(position.offset), attempt: 0, request: request)
        }
    }

    /// 挪到块里的那个点。离块的顶上不到两点就不必挪。
    /// 惰性栈里还没排出来的块先按估的高度占位，排出来以后上面的内容会挪动，所以过一会儿再对一次，没对上再挪。
    private func settle(on path: [Int], within: CGFloat, attempt: Int, request: Int) {
        // 对的过程中有了别的跳转、或者读者动了手：别再拽回去
        guard request == scroll.requestID else { return }
        guard let frame = layout.frames[BlockPath.id(path)] else { return }
        let target = frame.minY + within
        if within >= 2, abs(scroll.offset - target) >= 2 { scroll.jump(to: target) }
        guard attempt < 4 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            settle(on: path, within: within, attempt: attempt + 1, request: request)
        }
    }

    /// 按比例估一个顶层块：`fraction` 是读过的比例，估不准也比从头开始强
    private func estimatedPath(fraction: Double) -> [Int]? {
        guard let count = parsed?.blocks.count, count > 0 else { return nil }
        return [min(count - 1, Int(CGFloat(fraction) * CGFloat(count)))]
    }

    /// 不带动画地把一块滚到顶上。嵌套的块要等它所在的顶层块被实例化，所以先去顶层块，下一拍再去它，再下一拍做完。
    private func snap(_ proxy: ScrollViewProxy, to path: [Int], then completion: @escaping @MainActor () -> Void) {
        proxy.scrollTo(BlockPath.id(Array(path.prefix(1))), anchor: .top)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            if path.count > 1 { proxy.scrollTo(BlockPath.id(path), anchor: .top) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                MainActor.assumeIsolated { completion() }
            }
        }
    }

    /// 指向库里笔记的链接先弹预览（见 `follow`）；页内锚点（`#` 开头）在文内滚；其余链接交给系统打开
    private func handleLink(_ url: URL, in parsed: ParsedDocument) -> OpenURLAction.Result {
        if let target = InlineText.wikiTarget(of: url) {
            return follow(target, occurrence: InlineText.wikiOccurrence(of: url), in: parsed)
        }
        guard url.scheme == nil else {
            // 网页在 app 里打开，关掉就回到原文；别的地址（邮件、别的 app 的）交给系统
            if let link = ExternalLink(url) {
                external = link
                return .handled
            }
            // 交给系统是有意的：那是笔记里写明的地址（`mailto:`、`tel:`、`file://`、`obsidian://` 这些），
            // 用户点了才由系统打开。ReaMD 自己不读它，也不往库里写任何东西
            return .systemAction
        }
        // 相对路径指向库里的附件，不是网页：不交给系统去开
        guard let entry = parsed.resolveAnchor(url.absoluteString) else { return .discarded }
        jump(within: parsed, to: entry.path)
        return .handled
    }

    /// 双链、Markdown 写法的链接，指向库里的另一篇笔记：点第一下先弹预览，正在预览的那个链接再点一下才跳过去。
    /// 「正在预览的那个链接」按地址里带的「哪一块、第几个字符」认（见 `InlineText.wikiURL`），不按目标认：
    /// 同一篇里指向同一篇笔记的另处链接，点了还是先弹预览。
    /// 指向当前这篇里的标题的不预览，直接在文内滚。
    private func follow(_ target: String, occurrence: String?, in parsed: ParsedDocument) -> OpenURLAction.Result {
        guard case .vault(let note) = source, let link = vault.linkResolver(from: note)(target) else { return .discarded }
        if link.note == note, let heading = link.heading {
            // 指向当前这篇里的标题：不另开一层，就在文内滚
            peek = nil
            jump(within: parsed, to: Self.outlineEntry(for: heading, in: parsed)?.path ?? [0])
            return .handled
        }
        guard openNote != nil else { return .discarded }
        if let peek, peek.target == target, peek.occurrence == occurrence {
            open(peek)
        } else {
            // 点的是预览里面的链接时手指没按在正文上，预览留在原处，只换内容
            let spot = touch.count == peek?.touch ? peek?.spot : touch.spot
            peek = NotePreview(link: link, target: target, occurrence: occurrence, spot: spot, touch: touch.count)
        }
        return .handled
    }

    /// 从预览打开那篇笔记
    private func open(_ preview: NotePreview) {
        peek = nil
        openNote?(ReaderStop(note: preview.link.note, heading: preview.link.heading))
    }

    /// `[[笔记#标题]]` 里的标题对应哪个标题：先整段比，`一级#二级` 这种写法再按最后一级比；大小写不敏感
    static func outlineEntry(for heading: String, in parsed: ParsedDocument) -> OutlineEntry? {
        func match(_ text: String) -> OutlineEntry? {
            parsed.outline.first { $0.text.caseInsensitiveCompare(text) == .orderedSame }
        }
        return match(heading)
            ?? heading.split(separator: "#").last.flatMap { match(String($0).trimmingCharacters(in: .whitespaces)) }
    }

    // MARK: - 文内搜索

    /// 输入停顿一下再搜：边打字边跳，正文会跳来跳去。命中的地方在正文里衬上底色（见 `ReaderStyle.highlight`）。
    private func search(_ text: String) {
        searchTask?.cancel()
        guard let parsed else { return }
        searchTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            hits = parsed.search(text)
            hitIndex = 0
            if let first = hits.first { scroll.scroll(to: first.path) }
        }
    }

    /// 跳到上一处、下一处；到头了绕回另一头
    private func step(_ delta: Int) {
        guard !hits.isEmpty else { return }
        hitIndex = (hitIndex + delta + hits.count) % hits.count
        scroll.scroll(to: hits[hitIndex].path, anchor: .center)
    }

    // MARK: - 读到的位置

    private var readProgress: CGFloat {
        ReaderProgress.fraction(offset: scroll.offset, contentHeight: scroll.contentHeight, viewportHeight: scroll.viewportHeight)
    }

    /// 现成的文本不记进度，其余都记
    private var remembersProgress: Bool {
        if case .text = source { return false }
        return true
    }

    /// 可视顶边落在哪一块上。版面还没量出来时是 nil
    private var topBlock: (path: [Int], anchor: ReadingPosition.Anchor, frame: CGRect)? {
        guard parsed != nil, !layout.frames.isEmpty else { return nil }
        return layout.block(atTop: scroll.offset, in: anchors)
    }

    /// 现在读到哪：可视顶边落在哪一块上、离那一块的顶多远。顶边在第一块之前（标签那一行）就没有位置
    private func currentPosition(in parsed: ParsedDocument) -> ReadingPosition? {
        guard let top = topBlock else { return nil }
        return ReadingPosition(anchor: top.anchor, offset: Double(scroll.offset - top.frame.minY), fraction: Double(readProgress))
    }

    /// 现在读到哪个章节：可视顶边那一块所在的标题，给大纲标出来用
    private var currentSection: [Int]? {
        guard let top = topBlock else { return nil }
        return anchors.section(at: top.path)
    }

    private func restorePosition() {
        guard remembersProgress, let position = ReaderProgress.Store.position(of: document.id, in: positionsRaw) else { return }
        scroll.restore(position)
    }

    /// 存进度。在开头、或者读到了底就不存：这两种情况下次都从头上开始。
    private func savePosition() {
        guard opened, remembersProgress, parsed != nil, !layout.frames.isEmpty else { return }
        let position: ReadingPosition?
        if readProgress <= ReaderProgress.start || readProgress >= ReaderProgress.end {
            position = nil
        } else {
            position = currentPosition(in: parsed!)
        }
        guard let raw = ReaderProgress.Store.raw(positionsRaw, setting: position, for: document.id) else { return }
        positionsRaw = raw
    }
}

/// 文内搜索时贴在底部的一窄条：上一处、第几处共几处、下一处。没有命中时两个按钮按不动。
/// 底色是主题的纸色、按钮是主题的强调色——原来用系统的 `.bar` 材质和蓝色，羊皮深色下像两套界面拼在一起（12-23 前端评审 P0）。
private struct SearchBar: View {
    let count: Int
    let index: Int
    let theme: ReadingTheme
    let onStep: (Int) -> Void

    var body: some View {
        HStack(spacing: 22) {
            Button { onStep(-1) } label: { chevron("chevron.up") }
                .disabled(count == 0)
                .accessibilityLabel(String(localized: "上一处"))
            Text(count == 0 ? String(localized: "0 处") : String(localized: "\(index + 1) / \(count) 处"))
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(theme.secondary)
                .frame(minWidth: 84)
                .accessibilityIdentifier("search-count")
            Button { onStep(1) } label: { chevron("chevron.down") }
                .disabled(count == 0)
                .accessibilityLabel(String(localized: "下一处"))
        }
        .buttonStyle(.borderless)
        .frame(maxWidth: .infinity)
        .background(theme.background)
        .overlay(alignment: .top) { Rectangle().fill(theme.secondary.opacity(0.2)).frame(height: 1) }
        .tint(theme.accent)
    }

    /// 上下两处的箭头：图标本身只有十来点大，整个 44 点的方块都能点
    private func chevron(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }
}

/// 导航栏里看得见的那份标题。正文自己的一级标题还在屏幕上时它是透明的，下沿越过可视顶边后 24 点内淡到实。
/// 单独成一个视图：它只依赖滚动位置，滚动时重画的只有它（见 `ReaderScrollCoordinator` 的说明）。
private struct ReaderTitle: View {
    let title: String
    let scroll: ReaderScrollCoordinator
    /// 第一块是不是一级标题；不是就一直显示
    let hasOwnTitle: Bool

    var body: some View {
        Text(title)
            .lineLimit(1)
            .opacity(opacity)
            // 标题的无障碍名由 `navigationTitle` 给，这里只管看得见的
            .accessibilityHidden(true)
    }

    private var opacity: Double {
        guard hasOwnTitle, scroll.ownTitleBottom > 0 else { return hasOwnTitle ? 0 : 1 }
        return min(1, max(0, (scroll.offset - scroll.ownTitleBottom) / 24))
    }
}

/// 把自己（第一块）在正文坐标里的下沿报给滚动协调，导航栏的标题看它在不在屏幕上（见 `ReaderTitle`）。
/// 不是第一块、或第一块不是标题时 `scroll` 是 nil，什么都不做。
private struct OwnTitleFrame: ViewModifier {
    let scroll: ReaderScrollCoordinator?

    func body(content: Content) -> some View {
        if let scroll {
            if #available(iOS 18.0, *) {
                content.onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(ReaderLayout.contentSpace)).maxY } action: { _, bottom in
                    scroll.ownTitleBottom = bottom
                }
            } else {
                content.background {
                    GeometryReader { g in
                        Color.clear.preference(key: OwnTitleKey.self, value: g.frame(in: .named(ReaderLayout.contentSpace)).maxY)
                    }
                }
                .onPreferenceChange(OwnTitleKey.self) { scroll.ownTitleBottom = $0 }
            }
        } else {
            content
        }
    }
}

private struct OwnTitleKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// iOS 18 起可以按坐标直接滚到正文里的某一点；更早的系统上这个修饰符什么都不做。
private struct ScrollJumper: ViewModifier {
    let scroll: ReaderScrollCoordinator

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.modifier(CoordinateJumper(scroll: scroll))
        } else {
            content
        }
    }
}

@available(iOS 18.0, *)
private struct CoordinateJumper: ViewModifier {
    let scroll: ReaderScrollCoordinator
    @State private var position = ScrollPosition()

    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .onChange(of: scroll.jump) { _, jump in
                guard let jump else { return }
                position.scrollTo(y: jump.y)
            }
    }
}

#if DEBUG
/// 调试用：把滚动位置、内容高度、可视高度报给界面测试。字是透明的，只有一小块地方。
private struct DebugOffsetLabel: View {
    let scroll: ReaderScrollCoordinator

    var body: some View {
        // 不用字符串插值：它会给数字加千位分隔符
        Text([scroll.offset, scroll.contentHeight, scroll.viewportHeight].map { String(Int($0)) }.joined(separator: " "))
            .font(.system(size: 2))
            .foregroundStyle(.clear)
            .frame(width: 6, height: 6)
            .accessibilityIdentifier("debug-offset")
    }
}
#endif

private extension View {
    /// 12-22 立案的挂死（全屏看图点叉关闭，主线程在整页重排里不收敛）：
    /// `5ad0549` 把系统的 `.searchable` 换成自研输入条后引入——searchable 在场就不挂（按提交二分实锤：
    /// `4d7a68d` 及更早 3/3 过，`5ad0549` 起 3/3 挂；把 searchable 挂回去又过）。
    /// 但抽屉搜索框在推入阅读页时会闪现，正是 `5ad0549` 要修的毛病。
    /// 折中：挂一只「哑」searchable——iOS 26 起最小化（`searchToolbarBehavior(.minimize)`，字段收成小药丸，
    /// 不展开就没有闪现），词和唤起都用常量绑定，点菜单「搜索」只出我们自己的输入条，这只永远不被唤起。
    /// 26 以前的系统上没有最小化；挂死还没在那些系统上见过，闪现也只在 26 上见过（12-21 的证据是 26.5 模拟器），
    /// 所以那些系统不挂这只，维持 `5ad0549` 的样子。
    @ViewBuilder
    func dormantSearch() -> some View {
        if #available(iOS 26.0, *) {
            searchable(text: .constant(""), isPresented: .constant(false),
                       placement: .navigationBarDrawer(displayMode: .automatic), prompt: "搜索本文")
                .searchToolbarBehavior(.minimize)
        }
    }
}
