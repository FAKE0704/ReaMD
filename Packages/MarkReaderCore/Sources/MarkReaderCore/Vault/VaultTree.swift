import Foundation

/// 库首页文件树上的一个节点：文件夹，或者笔记。
public struct VaultEntry: Hashable, Sendable, Identifiable {
    /// 相对库根目录的路径：文件夹是 `日记`，笔记是 `日记/2026-12-18.md`。
    public let path: String
    /// 文件夹的名字；笔记是文件名，不含扩展名
    public let name: String
    /// 文件夹下面的内容，文件夹在前、笔记在后。笔记是 `nil`。
    public let children: [VaultEntry]?

    public var isFolder: Bool { children != nil }
    public var id: String { (isFolder ? "folder:" : "note:") + path }

    public init(path: String, name: String, children: [VaultEntry]?) {
        self.path = path
        self.name = name
        self.children = children
    }
}

/// 把库里的笔记按文件夹归成树。
public enum VaultTree {
    /// 同一个文件夹里文件夹在前、笔记在后，各自按名字排。没有笔记的文件夹不会出现。
    public static func make(from notes: [VaultNote]) -> [VaultEntry] {
        level(notes.map { (ArraySlice($0.path.split(separator: "/")), $0.path) }, parent: "")
    }

    /// `items` 是同一个文件夹里的内容：路径剩下的各级，和整条路径。
    private static func level(_ items: [(rest: ArraySlice<Substring>, path: String)], parent: String) -> [VaultEntry] {
        var folders: [String: [(rest: ArraySlice<Substring>, path: String)]] = [:]
        var notes: [VaultEntry] = []
        for item in items {
            guard let first = item.rest.first else { continue }
            if item.rest.count == 1 {
                notes.append(VaultEntry(path: item.path, name: (String(first) as NSString).deletingPathExtension, children: nil))
            } else {
                folders[String(first), default: []].append((item.rest.dropFirst(), item.path))
            }
        }
        let children = folders.keys.sorted(by: comesBefore).map { name in
            let folder = parent.isEmpty ? name : parent + "/" + name
            return VaultEntry(path: folder, name: name, children: level(folders[name] ?? [], parent: folder))
        }
        return children + notes.sorted { comesBefore($0.name, $1.name) }
    }

    /// 按名字排，数字按数值比：`笔记 2` 排在 `笔记 10` 前面
    private static func comesBefore(_ lhs: String, _ rhs: String) -> Bool {
        lhs.localizedStandardCompare(rhs) == .orderedAscending
    }
}
