import SwiftUI

/// 单份文档的书库：一份份导入的 Markdown 文件。没有打开库文件夹时，它就是首页；进库的入口也在这里。
struct LibraryView: View {
    @Environment(LibraryStore.self) private var library
    @Environment(VaultStore.self) private var vault
    @State private var showingImporter = false
    @State private var showingVaultPicker = false
    @State private var query = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    vaultEntry
                }
                Section {
                    ForEach(filteredDocs) { doc in
                        NavigationLink(value: doc) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(doc.name).font(.headline)
                                if let snippet = snippet(matching: query, in: doc) {
                                    Text(snippet).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                } else if let opened = doc.lastOpenedAt {
                                    Text(opened, format: .relative(presentation: .named))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                    // 删的是列表里看到的这一行。搜索时列表是筛过的，下标不能拿去用整个书库
                    .onDelete { offsets in offsets.map { filteredDocs[$0] }.forEach { library.remove($0) } }
                }
            }
            .navigationTitle("ReaMD")
            .navigationDestination(for: MarkdownDocument.self) { doc in
                ReaderView(document: doc)
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { showingImporter = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel(String(localized: "添加文件"))
                        .accessibilityIdentifier("import-files")
                }
            }
            .searchable(text: $query, prompt: "搜索标题与全文")
            // 一次可以选好几个，选中的都加进书库
            .fileImporter(
                isPresented: $showingImporter,
                allowedContentTypes: LibraryStore.importableTypes,
                allowsMultipleSelection: true
            ) { result in
                if case .success(let urls) = result {
                    for url in urls { library.add(url: url) }
                }
            }
        }
        // 选文件夹和选文件是两个选择器，挂在不同的视图上，免得互相顶掉
        .fileImporter(isPresented: $showingVaultPicker, allowedContentTypes: [.folder],
                      allowsMultipleSelection: false) { result in
            Task { await vault.open(result) }
        }
    }

    @ViewBuilder private var vaultEntry: some View {
        if case .unavailable = vault.state {
            VStack(alignment: .leading, spacing: 10) {
                Label("打不开库\(vault.name.map { "「\($0)」" } ?? "")", systemImage: "exclamationmark.triangle")
                Text("文件夹可能被移走或删除，或者在文件 App 里收回了访问权限。")
                    .font(.subheadline).foregroundStyle(.secondary)
                HStack {
                    Button("重新选择文件夹") { showingVaultPicker = true }
                    Spacer()
                    Button("不再使用", role: .destructive) { vault.close() }
                }
            }
        } else {
            Button { showingVaultPicker = true } label: {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("打开 Obsidian 库文件夹")
                        Text("选一次，以后一打开就直接进库").font(.caption).foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: "folder")
                }
            }
        }
    }
}


private extension LibraryView {
    /// 标题或全文匹配的文档（全文匹配时正文读取一次，书库量级小无压力）
    var filteredDocs: [MarkdownDocument] {
        guard query.count >= 1 else { return library.documents }
        return library.documents.filter { doc in
            doc.name.localizedCaseInsensitiveContains(query) || fullText(doc)?.localizedCaseInsensitiveContains(query) == true
        }
    }

    /// 命中全文时给出上下文摘录
    func snippet(matching query: String, in doc: MarkdownDocument) -> String? {
        guard query.count >= 1, !doc.name.localizedCaseInsensitiveContains(query),
              let text = fullText(doc),
              let r = text.range(of: query, options: .caseInsensitive) else { return nil }
        let start = max(text.startIndex, text.index(r.lowerBound, offsetBy: -24, limitedBy: text.startIndex) ?? text.startIndex)
        let end = min(text.endIndex, text.index(r.upperBound, offsetBy: 48, limitedBy: text.endIndex) ?? text.endIndex)
        return "…\(text[start..<end])…"
    }

    func fullText(_ doc: MarkdownDocument) -> String? {
        guard let url = library.resolve(doc) else { return nil }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return try? String(contentsOf: url, encoding: .utf8)
    }
}
