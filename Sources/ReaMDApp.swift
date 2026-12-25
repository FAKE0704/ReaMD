import SwiftUI

@main
struct ReaMDApp: App {
    @State private var library: LibraryStore
    /// 别的 app 送进来的文件（「用 ReaMD 打开」、分享、AirDrop）
    @State private var incoming: IncomingDocuments
    @State private var vault = VaultStore()

    init() {
        // 先注册随包的中文字体，再建各处的状态：ReaderFontSet 的探测在第一次排版时发生，得赶在它前面
        EmbeddedFonts.register()
        let library = LibraryStore()
        let incoming = IncomingDocuments(library: library)
        _library = State(initialValue: library)
        _incoming = State(initialValue: incoming)
        #if DEBUG
        // 调试参数 `-reamd.open <path>`：当作系统送来的文件，走同一段处理代码（界面测试用）
        for path in ReaderDebugOptions().opens { incoming.receive(URL(fileURLWithPath: path)) }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            root
                // 文件 App、微信、Safari 下载、AirDrop 里选了「用 ReaMD 打开」：系统把文件送过来，一次一个。
                // `onOpenURL` 是挂在视图上的，不是挂在场景上的
                .onOpenURL { incoming.receive($0) }
        }
    }

    private var root: some View {
        #if DEBUG
        Group {
            // 调试样稿（`-reamd.fixture <name>`、`-reamd.file <path>`）直接进阅读页，不经过书库
            if let fixture = ReaderDebugOptions().fixture {
                NavigationStack {
                    ReaderView(document: MarkdownDocument(name: fixture.title, bookmark: Data()),
                               source: .text(fixture.text))
                }
                .environment(library)
                .environment(vault)
            } else {
                home
            }
        }
        // `-reamd.mathReport`：启动后数一遍库里的公式画得出来多少（`MathCoverage`）
        .task { await MathCoverage.writeReportIfRequested() }
        #else
        home
        #endif
    }

    private var home: some View {
        HomeView()
            .environment(library)
            .environment(incoming)
            .environment(vault)
    }
}
