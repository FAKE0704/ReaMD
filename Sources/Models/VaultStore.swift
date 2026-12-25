import Foundation
import ReaMDCore
import Observation

/// 库文件夹：选一次、授权一次，之后每次启动直接进这个库。
/// 对库只读：不复制、不移动，也不往里写任何东西。
@MainActor
@Observable
final class VaultStore {
    enum State: Equatable {
        /// 没有选过库
        case closed
        /// 库正在打开
        case opening
        /// 记住的库打不开：文件夹被移走了，或者在文件 App 里收回了访问权限
        case unavailable
        case open
    }

    private static let key = "reamd.vault.v1"
    private static let historyKey = "reamd.reading-history.v1"
    private let defaults: UserDefaults
    /// 记住的授权
    private var saved: SavedVault?
    /// 阅读记录：每个库最近读过哪些笔记
    private var history = ReadingHistory()

    private(set) var state: State
    /// 库里的笔记，按路径排好
    private(set) var notes: [VaultNote] = []
    /// 库里的全部文件，按路径排；附件按它找
    private(set) var files: [String] = []
    /// 笔记按文件夹归成的树，首页的文件树
    private(set) var tree: [VaultEntry] = []
    /// 双链、嵌入里写的目标按它找到笔记和附件。别名录进来之后会换一个认得别名的。
    private(set) var index = VaultIndex(files: [])
    private var notesByPath: [String: VaultNote] = [:]
    /// 别名 → 用了它的笔记的路径。换了一批文件以后是空的，等后台读完笔记的开头再填（`loadAliases`）
    private var aliases: [String: [String]] = [:]
    /// 取别名时因为它在 iCloud 里、本地还没有而没读的笔记，回到前台时再读
    private var aliasesNotLocal: [VaultNote] = []
    /// 库文件夹的名字，首页标题用它
    private(set) var name: String?
    /// 当前库的根目录，没打开时是 nil
    private(set) var root: URL?
    /// 打开当前库时拿到了访问权，关闭时要配对地收回
    private var accessing = false
    /// 每次打开、关闭都加一。后台打开回来时对不上号，说明期间换过库或关了库，结果作废。
    private var generation = 0

    init(defaults: UserDefaults = .standard) {
        StorageKeys.migrateOldNames(defaults)
        self.defaults = defaults
        let saved = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(SavedVault.self, from: $0) }
        self.saved = saved
        history = defaults.data(forKey: Self.historyKey).flatMap { try? JSONDecoder().decode(ReadingHistory.self, from: $0) }
            ?? ReadingHistory()
        name = saved?.name
        state = saved == nil ? .closed : .opening
        // 一建好就在后台开始打开，不等主线程空闲：解析书签、列笔记和首帧排版同时进行
        let request = Self.firstAtLaunch.map(VaultAccess.Request.picked)
            ?? saved.map(VaultAccess.Request.remembered)
        if let request { begin(request) }
    }

    #if DEBUG
    /// 调试参数 `-reamd.vault <path>` 指定的文件夹：启动就把它当库打开，不用去文件选择器里点。
    /// 和手选一样会记住；不想保留就在库首页的菜单里关掉。
    private static var firstAtLaunch: URL? {
        ReaderDebugOptions().vault.map { URL(fileURLWithPath: $0) }
    }
    #else
    private static var firstAtLaunch: URL? { nil }
    #endif

    var isOpen: Bool { state == .open }

    /// 选好了一个文件夹：记住它，换到它
    func open(_ url: URL) async {
        begin(.picked(url))
    }

    func open(_ result: Result<[URL], Error>) async {
        if case .success(let urls) = result, let url = urls.first { await open(url) }
    }

    /// 不用这个库了：收回访问权限，也忘掉它
    func close() {
        release()
        saved = nil
        defaults.removeObject(forKey: Self.key)
        name = nil
        state = .closed
    }

    /// 最近读过的笔记，最近读的在前；已经不在库里的不列
    var recentNotes: [VaultNote] {
        guard let key = historyKey else { return [] }
        return history.recentNotes(in: key).compactMap { notesByPath[$0] }
    }

    /// 最近读过的一篇：笔记和打开的时间
    struct RecentEntry: Identifiable, Equatable {
        let note: VaultNote
        let openedAt: Date
        var id: UUID { note.id }
    }

    /// 最近读过的笔记带着打开的时间，最近读的在前；已经不在库里的不列
    var recentEntries: [RecentEntry] {
        guard let key = historyKey else { return [] }
        return history.recentEntries(in: key).compactMap { entry in notesByPath[entry.note].map { RecentEntry(note: $0, openedAt: entry.openedAt) } }
    }

    /// 继续阅读的那一篇：最近读过、而且有记下的阅读位置的（读到底会把位置清掉，读完的不算）。没有是 nil
    func continuingNote(positionsRaw: String) -> VaultNote? {
        recentNotes.first { ReaderProgress.Store.position(of: $0.id, in: positionsRaw) != nil }
    }

    /// 文件树里展开着的文件夹（相对库根目录的路径），按库记住、跨启动保留（见 `VaultUIState`）
    private(set) var expanded: Set<String> = []

    /// 展开或收起一个文件夹，记进这个库的状态
    func setFolder(_ folder: String, expanded open: Bool) {
        if open { expanded.insert(folder) } else { expanded.remove(folder) }
        guard let key = historyKey else { return }
        VaultUIState.Store.save(VaultUIState(expanded: expanded), vault: key, to: defaults)
    }

    /// 库打开后：把它上次展开着的文件夹找回来，库里已经没有的不再留
    private func restoreExpandedState() {
        guard let key = historyKey else { return }
        var folders: Set<String> = []
        func collect(_ entries: [VaultEntry]) {
            for entry in entries where entry.isFolder {
                folders.insert(entry.path)
                collect(entry.children ?? [])
            }
        }
        collect(tree)
        expanded = VaultUIState.Store.load(defaults, vault: key).expanded.intersection(folders)
    }

    /// 阅读页里解析双链用：从 `note` 这篇出发，目标落到哪篇笔记、哪个标题；库里没有就是 `nil`
    func linkResolver(from note: VaultNote) -> (String) -> VaultIndex.Link? {
        let index = index
        return { target in index.resolve(target, from: note) }
    }

    /// 阅读页里看 Markdown 写法的链接用：从 `note` 这篇出发，括号里的目标在库里指什么
    func markdownLinkResolver(from note: VaultNote) -> (String) -> VaultIndex.LinkTarget? {
        let index = index
        return { index.markdownLink($0, from: note) }
    }

    /// 阅读页里找附件用：从 `note` 这篇出发，写出来的路径或文件名在库里的地址；库里没有就是 nil
    func fileResolver(from note: VaultNote) -> (String) -> URL? {
        guard let root else { return { _ in nil } }
        let index = index
        let folder = note.folder ?? ""
        return { path in index.asset(path, in: folder).map { root.appendingPathComponent($0) } }
    }

    /// 读一篇笔记的正文：文件在后台读，不挡界面；读不了返回 nil
    func load(_ note: VaultNote) async -> String? {
        guard let root else { return nil }
        return await Task.detached(priority: .userInitiated) {
            try? String(contentsOf: note.url(in: root), encoding: .utf8)
        }.value
    }

    /// 打开了一篇笔记：记进阅读记录
    func didRead(_ note: VaultNote) {
        guard let key = historyKey else { return }
        history.record(note.path, in: key)
        if let data = try? JSONEncoder().encode(history) { defaults.set(data, forKey: Self.historyKey) }
    }

    /// 阅读记录按库分开记，用库根目录的路径认库
    private var historyKey: String? { root?.path }

    /// 开始打开：先在后台解析书签、列笔记，开完回主线程应用结果（`finish`）。
    /// 启动时和选了新文件夹都走这里。
    private func begin(_ request: VaultAccess.Request) {
        release()
        state = .opening
        generation += 1
        let current = generation
        Task.detached(priority: .userInitiated) {
            let outcome = VaultAccess.open(request)
            await self.finish(outcome, generation: current)
        }
    }

    private func finish(_ outcome: VaultAccess.Outcome, generation current: Int) {
        guard current == generation else {
            // 等待期间换了库或关了库：结果作废，它拿到的访问权也要放掉
            if let opened = outcome.opened, opened.accessing { opened.root.stopAccessingSecurityScopedResource() }
            return
        }
        name = outcome.name
        if let saved = outcome.saved, saved != self.saved {
            self.saved = saved
            defaults.set(try? JSONEncoder().encode(saved), forKey: Self.key)
        }
        guard let opened = outcome.opened else {
            state = .unavailable
            return
        }
        root = opened.root
        accessing = opened.accessing
        show(opened.scan)
        restoreExpandedState()
        state = .open
        loadAliases()
    }

    /// 别名要把每篇笔记的开头都读一遍，慢一些：列表出来之后再在后台做。做完之前指向别名的双链是找不到的。
    /// 笔记在 iCloud 里、还没下载到本地的这次不读，记下来，回到前台时再读（`loadAliasesNotLocalYet`）。
    private func loadAliases() {
        loadAliases(for: notes)
    }

    private func loadAliases(for notes: [VaultNote]) {
        guard let root, !notes.isEmpty else { return }
        let current = generation
        Task.detached(priority: .utility) {
            // 读不读的取舍在 Core 的 `NoteHead.shouldRead`，这里只去问每个文件在 iCloud 里的情况。
            // 模拟器上没有 iCloud，这条路要到真机上看
            let scan = VaultScanner.aliases(in: root, notes: notes, cloud: VaultAccess.cloudState(of:))
            await self.finishAliases(scan, generation: current)
        }
    }

    /// 回到前台时调用：上一次取别名时有笔记在 iCloud 里、本地还没有，现在再读一遍。
    /// 已经下载下来的就能取到别名；还没下载的继续等下一次
    func loadAliasesNotLocalYet() {
        guard !aliasesNotLocal.isEmpty else { return }
        let pending = aliasesNotLocal
        aliasesNotLocal = []
        loadAliases(for: pending)
    }

    private func finishAliases(_ scan: AliasScan, generation current: Int) {
        // 扫完之前换过库或关了库：结果作废
        guard current == generation else { return }
        // 再读一遍跳过的那些时，原先读到的不丢
        aliases = aliases.merging(scan.aliases) { mine, theirs in mine + theirs }
        aliasesNotLocal = scan.skipped
        index = VaultIndex(files: files, aliases: aliases)
    }

    /// 换了一批文件：重排文件树和索引
    private func show(_ scan: VaultScan) {
        notes = scan.notes
        files = scan.files
        tree = VaultTree.make(from: scan.notes)
        index = VaultIndex(files: scan.files)
        notesByPath = Dictionary(scan.notes.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        aliases = [:]
        aliasesNotLocal = []
    }

    /// 不再访问当前的库
    private func release() {
        generation += 1
        if accessing { root?.stopAccessingSecurityScopedResource() }
        accessing = false
        root = nil
        expanded = []
        show(VaultScan(files: [], notes: []))
    }
}

/// 记住的库：文件夹的名字和它的安全书签
struct SavedVault: Codable, Equatable, Sendable {
    var name: String
    var bookmark: Data
}

/// 文件夹授权的底层操作：建书签、解析书签、开关访问、列文件。都是阻塞调用，放到后台线程执行。
enum VaultAccess {
    /// 要打开哪个库
    enum Request: Sendable {
        /// 上次记住的那个
        case remembered(SavedVault)
        /// 刚在文件选择器里选的文件夹
        case picked(URL)
    }

    struct Opened: Sendable {
        let root: URL
        let scan: VaultScan
        /// 解析时书签过期了，这里就是新建的那个；没过期时和原来的一样
        let bookmark: Data
        /// `start` 拿到了访问权，关闭时要配对地 `stop`
        let accessing: Bool
    }

    struct Outcome: Sendable {
        /// 库的名字，打不开时也用它来提示
        let name: String
        /// 要记住的授权；建不出来时是 nil，原来记住的不动
        let saved: SavedVault?
        /// 打开的结果，打不开时是 nil
        let opened: Opened?
    }

    static func open(_ request: Request) -> Outcome {
        // 记住的书签直接用，刚选的文件夹现建一个
        let saved: SavedVault?
        let fallbackName: String
        switch request {
        case .remembered(let remembered):
            saved = remembered
            fallbackName = remembered.name
        case .picked(let url):
            saved = remember(url)
            fallbackName = name(of: url)
        }
        guard let saved, let opened = open(saved) else {
            return Outcome(name: fallbackName, saved: nil, opened: nil)
        }
        // 解析时书签过期了，就把新的记下来
        return Outcome(name: saved.name, saved: SavedVault(name: saved.name, bookmark: opened.bookmark), opened: opened)
    }

    /// 刚选的文件夹：建一个书签，下次启动凭它再进来
    private static func remember(_ picked: URL) -> SavedVault? {
        let scoped = picked.startAccessingSecurityScopedResource()
        defer { if scoped { picked.stopAccessingSecurityScopedResource() } }
        guard let bookmark = try? picked.bookmarkData() else { return nil }
        return SavedVault(name: name(of: picked), bookmark: bookmark)
    }

    /// 凭书签回到文件夹，开始访问并列出笔记。访问一直开着，直到换库或关闭。
    private static func open(_ saved: SavedVault) -> Opened? {
        var stale = false
        guard let root = try? URL(resolvingBookmarkData: saved.bookmark, options: [], relativeTo: nil,
                                   bookmarkDataIsStale: &stale) else { return nil }
        let accessing = root.startAccessingSecurityScopedResource()
        guard let scan = try? VaultScanner.scan(in: root) else {
            if accessing { root.stopAccessingSecurityScopedResource() }
            return nil
        }
        let bookmark = stale ? (try? root.bookmarkData()) ?? saved.bookmark : saved.bookmark
        return Opened(root: root, scan: scan, bookmark: bookmark, accessing: accessing)
    }

    /// 文件 App 里显示的名字。目录的真实名字可能不一样（iCloud 里的「Obsidian」目录其实叫 Documents）。
    static func name(of folder: URL) -> String {
        let displayName = try? folder.resourceValues(forKeys: [.localizedNameKey]).localizedName
        return displayName.flatMap { $0.isEmpty ? nil : $0 } ?? folder.lastPathComponent
    }

    /// 一个文件在 iCloud 里、本地有没有。只问资源值、只做换算，读不读的取舍在 Core 的 `NoteHead.shouldRead`。
    /// 阻塞调用，在后台线程用
    static func cloudState(of url: URL) -> NoteHead.Cloud {
        let values = try? url.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey])
        return NoteHead.cloud(isUbiquitous: values?.isUbiquitousItem,
                              downloading: values?.ubiquitousItemDownloadingStatus.flatMap { NoteHead.Downloading($0) })
    }
}

extension NoteHead.Downloading {
    /// Foundation 说的下载情况换成这里的；没见过的算问不出。
    /// 放在 app 这边而不放进 Core：Core 在 Linux 上也要编得过，那边没有 Foundation 的这个类型。
    /// Foundation 那个是字符串常量，不是封闭的枚举，所以用 default 兜住没见过的值
    init?(_ status: URLUbiquitousItemDownloadingStatus) {
        switch status {
        case .current:
            self = .current
        case .downloaded:
            self = .downloaded
        case .notDownloaded:
            self = .notDownloaded
        default:
            return nil
        }
    }
}
