import Foundation

/// 双链或嵌入里 `[[…]]` 写的目标，`|` 前面的那一部分。三种写法：`笔记名`、`笔记名#标题`、`笔记名#^块编号`；
/// 笔记名可以是库里的路径，`#` 前面空着就是当前这篇。
public struct WikiTarget: Hashable, Sendable {
    /// `#` 前面的部分：去了首尾空白，还原了百分号编码。指向当前这篇时是空串
    public let path: String
    /// `#` 后面的标题文字；没写是 `nil`
    public let heading: String?
    /// `#^` 后面的块编号；没写是 `nil`
    public let block: String?

    public init(_ raw: String) {
        self.init(raw, encodedFragment: false)
    }

    /// Markdown 写法的链接 `[文字](笔记.md#标题)` 括号里的目标。和双链只差一处：`#` 后面的标题、块编号也还原了百分号编码
    /// （Obsidian 写这种链接时空格、中文都可能被编成 `%20`、`%E…`）
    public init(markdownLink raw: String) {
        self.init(raw, encodedFragment: true)
    }

    private init(_ raw: String, encodedFragment: Bool) {
        func restored(_ text: String) -> String {
            encodedFragment ? (text.removingPercentEncoding ?? text) : text
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let hash = trimmed.firstIndex(of: "#") {
            let fragment = trimmed[trimmed.index(after: hash)...].trimmingCharacters(in: .whitespaces)
            path = Self.decoded(String(trimmed[..<hash]))
            if fragment.hasPrefix("^") {
                block = restored(String(fragment.dropFirst()))
                heading = nil
            } else {
                block = nil
                heading = fragment.isEmpty ? nil : restored(fragment)
            }
        } else {
            path = Self.decoded(trimmed)
            heading = nil
            block = nil
        }
    }

    /// 没写别名时显示的文字。写了路径就照原样显示路径，带了标题在后面接「> 标题」；只写标题就显示标题。
    public var label: String {
        let shown = path.contains("/") ? path : (path as NSString).deletingPathExtension
        guard let heading else { return shown }
        return path.isEmpty ? heading : "\(shown) > \(heading)"
    }

    private static func decoded(_ text: String) -> String {
        text.removingPercentEncoding ?? text
    }
}

/// 库的索引：双链、嵌入里写的目标，按 Obsidian 的规则找到对应的笔记或附件。
///
/// 目标省略 `.md`。只写名字时先看当前笔记所在的文件夹，再在库里找同名的笔记，同名有好几篇时取路径最短的那篇；
/// 写了路径时先按当前文件夹往上接，再按库根目录，以 `/` 开头的只按库根目录。大小写和 Unicode 的组合形式不计较。
/// 附件同一个找法，只是不限于笔记，也不补扩展名。信息头里写了别名的笔记，别名也当名字认，排在真名后面。
public struct VaultIndex: Sendable {
    /// 解析出来的链接：落到哪篇笔记、哪个标题，没写别名时显示什么
    public struct Link: Hashable, Sendable {
        public let note: VaultNote
        /// `#` 后面的标题文字；没写是 `nil`。块编号（`#^…`）不定位，当没写
        public let heading: String?
        public let label: String
    }

    /// Markdown 写法的链接 `[文字](目标)` 在库里指什么
    public enum LinkTarget: Hashable, Sendable {
        /// 库里的笔记，可以带标题
        case note(Link)
        /// 库里的附件：在，但不是笔记
        case attachment
        /// 库里没有这个文件：写错了，或者是网页那种相对路径
        case missing
        /// 和库无关：网页、邮件、别的 app 的地址，或者这篇里的标题（`#` 开头）
        case elsewhere
    }

    /// 笔记：规范化后的路径 → 笔记
    private let byPath: [String: VaultNote]
    /// 小写的路径 → 库里的写法，所有文件都在内
    private let spellings: [String: String]
    /// 小写的文件名（不含扩展名）→ 同名笔记的路径，路径最短的在前
    private let pathsByName: [String: [String]]
    /// 小写的文件名（带扩展名）→ 同名文件的路径，路径最短的在前
    private let filesByName: [String: [String]]
    /// 小写的别名 → 用了这个别名的笔记的路径，路径最短的在前
    private let notesByAlias: [String: [String]]

    /// 库里的全部文件；只记笔记时直接把笔记的路径给进来。`aliases` 由 `VaultScanner.aliases` 扫出来。
    public init(files: [String], aliases: [String: [String]] = [:]) {
        let notes = files.filter(VaultNote.isNote).map(VaultNote.init(path:))
        var byPath: [String: VaultNote] = [:]
        var spellings: [String: String] = [:]
        var byName: [String: [String]] = [:]
        var byFileName: [String: [String]] = [:]
        for note in notes {
            let path = Self.key(note.path)
            byPath[path] = note
            byName[Self.key(Self.plainName(path)).lowercased(), default: []].append(path)
        }
        for file in files {
            let path = Self.key(file)
            spellings[path.lowercased()] = path
            byFileName[Self.key(Self.fileName(path)).lowercased(), default: []].append(path)
        }
        self.byPath = byPath
        self.spellings = spellings
        pathsByName = byName.mapValues { $0.sorted(by: Self.comesBefore) }
        filesByName = byFileName.mapValues { $0.sorted(by: Self.comesBefore) }
        notesByAlias = aliases.reduce(into: [:]) { out, pair in
            out[Self.key(pair.key).lowercased()] = pair.value.filter { path in byPath[Self.key(path)] != nil }.sorted(by: Self.comesBefore)
        }
    }

    public init(_ notes: [VaultNote]) {
        self.init(files: notes.map(\.path))
    }

    /// 双链、嵌入、Markdown 写法的链接里写的目标落到哪篇笔记、哪个标题；库里没有就是 `nil`。
    /// `current` 是写这个链接的笔记：只写名字时从它的文件夹找起，`[[#标题]]` 指的就是它。
    /// Markdown 写法的链接 `[文字](笔记.md#标题)` 和双链一个找法：目标里带着 `.md` 也认，标题被编成百分号编码的也认。
    public func resolve(_ raw: String, from current: VaultNote) -> Link? {
        let plain = WikiTarget(raw)
        let decoded = WikiTarget(markdownLink: raw)
        // 标题、块编号里有百分号编码的，按还原以后的找
        return resolve(raw, target: decoded.heading != plain.heading || decoded.block != plain.block ? decoded : plain,
                       from: current)
    }

    private func resolve(_ raw: String, target: WikiTarget, from current: VaultNote) -> Link? {
        let folder = current.folder ?? ""
        // 指向当前这篇里的某个标题
        if target.path.isEmpty { return Link(note: current, heading: target.heading, label: target.label) }
        // 文件名里带 `#` 时先整串当文件名找一次：`[[C#入门]]` 是一篇笔记，不是「C」的「入门」标题
        if target.heading != nil || target.block != nil, let whole = lookup(raw, folder: folder) {
            return Link(note: whole, heading: nil, label: Self.plainLabel(raw))
        }
        guard let note = lookup(target.path, folder: folder) else { return nil }
        return Link(note: note, heading: target.heading, label: target.label)
    }

    /// 库里有没有这个路径上的笔记。只按路径认，补上省略的扩展名，不做别的推断
    public func contains(_ path: String) -> Bool {
        exact(path) != nil
    }

    /// `[文字](目标)` 这种 Markdown 写法的链接指向什么。目标先按双链的找法找笔记，找不到再看是不是库里的附件。
    public func markdownLink(_ destination: String, from current: VaultNote) -> LinkTarget {
        guard !destination.isEmpty, URL(string: destination)?.scheme == nil else { return .elsewhere }
        if destination.hasPrefix("#") { return .elsewhere }
        if let link = resolve(destination, from: current) { return .note(link) }
        return asset(destination, in: current.folder ?? "") == nil ? .missing : .attachment
    }

    /// 嵌入的附件（图片、PDF 这些）在库里的路径，找不到是 `nil`。找法和笔记一样，只是文件名上带着扩展名、不补。
    public func asset(_ raw: String, in folder: String) -> String? {
        let target = WikiTarget(raw).path
        guard !target.isEmpty else { return nil }
        if target.contains("/") {
            return target.hasPrefix("/") ? file(target.dropFirst().description)
                : Self.normalized((folder.isEmpty ? "" : folder + "/") + target).flatMap(file) ?? file(target)
        }
        let local = folder.isEmpty ? target : folder + "/" + target
        return file(local) ?? filesByName[Self.key(target).lowercased()]?.first
    }

    /// 写了路径就按路径找，只写名字就先看 `folder` 里、再看全库同名
    private func lookup(_ path: String, folder: String) -> VaultNote? {
        guard !path.isEmpty else { return nil }
        guard path.contains("/") else {
            // 写全了扩展名的也按名字找：卡片盒笔记法.md 和卡片盒笔记法 是同一篇。
            // 别的扩展名是别的文件（首页.json 不是笔记），不去掉
            let name = VaultNote.isNote(path) ? Self.plainName(path) : path
            let key = Self.key(name).lowercased()
            // 真名优先于别名
            return exact(folder.isEmpty ? path : folder + "/" + path)
                ?? pathsByName[key]?.first.flatMap { byPath[$0] }
                ?? notesByAlias[key]?.first.flatMap { byPath[$0] }
        }
        if path.hasPrefix("/") { return exact(String(path.dropFirst())) }
        return Self.normalized(folder + "/" + path).flatMap(exact) ?? exact(path)
    }

    /// 按路径找笔记：补上省略的扩展名
    private func exact(_ path: String) -> VaultNote? {
        [Self.key(path), Self.key(path) + ".md", Self.key(path) + ".markdown"].lazy.compactMap { file($0) }.first.flatMap { byPath[$0] }
    }

    /// 按路径找文件，大小写不敏感；返回库里的写法
    private func file(_ path: String) -> String? {
        let key = Self.key(path)
        return spellings[key.lowercased()]
    }

    /// 整串当文件名时的显示：去首尾空白，名字上带的扩展名不显示
    private static func plainLabel(_ raw: String) -> String {
        let shown = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return shown.contains("/") ? shown : (shown as NSString).deletingPathExtension
    }

    private static func plainName(_ path: String) -> String {
        ((path.split(separator: "/").last.map(String.init) ?? path) as NSString).deletingPathExtension
    }

    private static func fileName(_ path: String) -> String {
        path.split(separator: "/").last.map(String.init) ?? path
    }

    /// 路径的比较键：统一成预组合形式
    private static func key(_ path: String) -> String {
        path.precomposedStringWithCanonicalMapping
    }

    /// 把 `.`、`..` 收拾掉的路径；越出库根目录时是 nil
    private static func normalized(_ path: String) -> String? {
        var parts: [Substring] = []
        for component in path.split(separator: "/") {
            switch component {
            case ".", "": continue
            case "..":
                guard !parts.isEmpty else { return nil }
                parts.removeLast()
            default: parts.append(component)
            }
        }
        return parts.joined(separator: "/")
    }

    /// 同名笔记谁排前面：层级浅的在前，同层按名字
    private static func comesBefore(_ lhs: String, _ rhs: String) -> Bool {
        let depth = lhs.split(separator: "/").count
        let other = rhs.split(separator: "/").count
        return depth != other ? depth < other : lhs.localizedStandardCompare(rhs) == .orderedAscending
    }
}
