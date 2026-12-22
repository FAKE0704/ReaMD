import SwiftUI

/// 首页：打开着库文件夹就直接进库，否则是单份文档的书库。
/// 别的 app 送进来的文件不进库视图：直接在首页上盖一个阅读页，关掉以后回到原来所在的那个首页，
/// 文件在单份文档的书库里。
struct HomeView: View {
    @Environment(VaultStore.self) private var vault
    @Environment(IncomingDocuments.self) private var incoming
    /// 盖在首页上读的那份文档；关掉以后是 nil
    @State private var opened: MarkdownDocument?

    var body: some View {
        Group {
            if vault.isOpen || vault.state == .opening {
                VaultView()
            } else {
                LibraryView()
            }
        }
        .fullScreenCover(item: $opened) { document in
            NavigationStack { ReaderView(document: document) { opened = nil } }
        }
        // 冷启动如果是别人把文件送过来引起的，文件在首页出来之前就到了：等首页出来再盖上去
        .task { showPending() }
        .onChange(of: incoming.pending) { _, _ in showPending() }
    }

    private func showPending() {
        if let document = incoming.takePending() { opened = document }
    }
}
