import SwiftUI

struct LibraryView: View {
    @Environment(LibraryStore.self) private var library
    @State private var showingImporter = false
    @State private var query = ""

    var body: some View {
        NavigationStack {
            Group {
                if library.documents.isEmpty {
                    ContentUnavailableView(
                        "还没有文档",
                        systemImage: "doc.text",
                        description: Text("导入一份 Markdown 文件开始阅读")
                    )
                } else {
                    List {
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
                        .onDelete { library.documents.remove(atOffsets: $0) }
                    }
                }
            }
            .navigationTitle("MarkReader")
            .navigationDestination(for: MarkdownDocument.self) { doc in
                ReaderView(document: doc)
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { showingImporter = true } label: { Image(systemName: "plus") }
                }
            }
            .searchable(text: $query, prompt: "搜索标题与全文")
            .fileImporter(
                isPresented: $showingImporter,
                allowedContentTypes: [.text, .data],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let url = urls.first {
                    library.add(url: url)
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
