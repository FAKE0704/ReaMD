import Foundation

/// 库里的一篇笔记。按相对库根目录的路径识别，文件改名或移动后就算另一篇。
public struct VaultNote: Identifiable, Hashable, Sendable {
    /// 相对库根目录的路径，分隔符是 `/`，如 `日记/2026-12-18.md`
    public let path: String
    /// 由路径算出来，每次启动都一样；阅读进度按它记
    public let id: UUID

    public init(path: String) {
        self.path = path
        self.id = StableID.uuid(for: path)
    }

    /// 文件名，不含扩展名
    public var name: String {
        let fileName = path.split(separator: "/").last.map(String.init) ?? path
        return (fileName as NSString).deletingPathExtension
    }

    /// 所在文件夹（相对库根目录）；在库根目录下是 nil
    public var folder: String? {
        let components = path.split(separator: "/")
        return components.count > 1 ? components.dropLast().joined(separator: "/") : nil
    }

    /// 这篇笔记在库里的位置
    public func url(in root: URL) -> URL {
        root.appendingPathComponent(path)
    }
}

/// 由字符串算出一个每次都一样的 UUID。只是认笔记用的，不求加密强度，但求不同的字符串几乎不撞上。
/// 用 FNV-1a 正着、倒着各算一个 64 位数拼起来；只用整数运算，不依赖任何库，Linux 上也能跑。
private enum StableID {
    private static let prime: UInt64 = 0x100000001b3
    private static let offsets: (UInt64, UInt64) = (0xcbf29ce484222325, 0x84222325cbf29ce4)

    static func uuid(for text: String) -> UUID {
        let bytes = Array(text.utf8)
        var forward = offsets.0
        var backward = offsets.1
        for (a, b) in zip(bytes, bytes.reversed()) {
            forward = (forward ^ UInt64(a)) &* prime
            backward = (backward ^ UInt64(b)) &* prime
        }
        let raw = withUnsafeBytes(of: (forward.bigEndian, backward.bigEndian)) { $0.loadUnaligned(as: uuid_t.self) }
        return UUID(uuid: raw)
    }
}

/// 扫描一个库的结果。
public struct VaultScan: Sendable {
    /// 所有不隐藏的文件，相对库根目录，按路径排
    public let files: [String]
    /// 其中的笔记
    public let notes: [VaultNote]

    public init(files: [String], notes: [VaultNote]) {
        self.files = files
        self.notes = notes
    }
}

/// 认笔记的扩展名
public extension VaultNote {
    static let extensions: Set<String> = ["md", "markdown"]

    static func isNote(_ path: String) -> Bool {
        extensions.contains((path as NSString).pathExtension.lowercased())
    }
}

/// 列出库里的文件：各层子文件夹都在内，按路径排。
/// 隐藏的文件和文件夹（`.obsidian`、`.trash`、`.git` 这些）不算库的内容，不列。
public enum VaultScanner {
    /// `root` 打不开时抛错
    public static func scan(in root: URL) throws -> VaultScan {
        guard (try? root.checkResourceIsReachable()) == true else { throw CocoaError(.fileReadNoSuchFile) }
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil,
                                                               options: .skipsHiddenFiles) else {
            throw CocoaError(.fileReadUnknown)
        }
        // 相对路径取地址末尾的几级，级数就是枚举器的 level（库根目录下是 1）。
        // 不按根目录的分量数去截：根目录的写法里带符号链接时，和枚举出的地址对不上。
        var files: [String] = []
        while let url = enumerator.nextObject() as? URL {
            files.append(url.pathComponents.suffix(enumerator.level).joined(separator: "/"))
        }
        files.sort { $0.localizedStandardCompare($1) == .orderedAscending }
        return VaultScan(files: files, notes: files.filter(VaultNote.isNote).map(VaultNote.init(path:)))
    }

    /// 只要笔记
    public static func notes(in root: URL) throws -> [VaultNote] {
        try scan(in: root).notes
    }

    /// 读每篇笔记开头的信息头，把里面的别名收拢：别名 → 用了它的笔记的路径。
    /// 只读文件开头的一小段，整篇不读。
    public static func aliases(in root: URL, notes: [VaultNote]) -> [String: [String]] {
        aliases(in: root, notes: notes, cloud: { _ in .local }).aliases
    }

    /// 同上，只是读之前先问 `cloud` 这篇在 iCloud 里、本地有没有。本地没有的不读，记在 `skipped` 里，
    /// 等下载到本地以后再读（取舍见 `NoteHead.shouldRead`）。`cloud` 会碰文件系统，在这里按顺序每篇问一次。
    public static func aliases(in root: URL, notes: [VaultNote], cloud: (URL) -> NoteHead.Cloud) -> AliasScan {
        var out: [String: [String]] = [:]
        var skipped: [VaultNote] = []
        for note in notes {
            let url = note.url(in: root)
            guard NoteHead.shouldRead(cloud(url)) else {
                skipped.append(note)
                continue
            }
            for alias in DocumentMetadata.read(from: head(of: url)).aliases {
                out[alias, default: []].append(note.path)
            }
        }
        return AliasScan(aliases: out, skipped: skipped)
    }

    /// 文件开头的一段。信息头在最前面，读这么多就够；末尾被截断的多字节字符会变成替换符，不要紧。
    private static func head(of url: URL) -> String {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return "" }
        defer { try? handle.close() }
        return String(decoding: (try? handle.read(upToCount: 16_384)) ?? Data(), as: UTF8.self)
    }
}

/// 扫一遍别名的结果。
public struct AliasScan: Sendable {
    /// 别名 → 用了它的笔记的路径
    public let aliases: [String: [String]]
    /// 这次没读的笔记：它们在 iCloud 里，本地还没有
    public let skipped: [VaultNote]

    public init(aliases: [String: [String]], skipped: [VaultNote]) {
        self.aliases = aliases
        self.skipped = skipped
    }
}

/// 取别名之前读不读一篇笔记的开头。只做判断，不碰文件系统：文件的事由调用方去问
/// （`VaultScanner.aliases` 的 `cloud`），取舍写在这里，单测把各种组合测全。
public enum NoteHead {
    /// iCloud 说的下载情况。还在下载的，iCloud 也报「没下载」，所以只有这三种
    public enum Downloading: Hashable, Sendable {
        /// 本地有，而且是最新的
        case current
        /// 本地有，但不是最新的
        case downloaded
        /// 本地没有
        case notDownloaded
    }

    /// 一篇笔记在 iCloud 里的情况
    public enum Cloud: Hashable, Sendable {
        /// 不在 iCloud 里（本地的文件夹），或者问不出在不在
        case local
        /// 在 iCloud 里，本地有
        case downloaded
        /// 在 iCloud 里，本地没有（还没下载，或者还在下载）
        case notDownloaded
        /// 在 iCloud 里，问不出本地有没有
        case unknown
    }

    /// 读不读。本地没有的不读：在 iOS 上一读，系统就把它下载下来；取别名要把每篇笔记的开头都读一遍，
    /// 一个没下载完的库会被挨个下载一遍，又慢又费流量。本地有、但不是最新的照旧读（有新版本 iCloud 会自己下载）。
    /// 问不出下载情况的照旧读：只有明知本地没有才跳过，不然取不到状态的时候别名永远读不到。
    public static func shouldRead(_ cloud: Cloud) -> Bool {
        switch cloud {
        case .local, .downloaded, .unknown:
            return true
        case .notDownloaded:
            return false
        }
    }

    /// 由问到的两件事归纳出情况。问不出（nil）按「不在 iCloud 里」「问不出」算。
    /// 不直接用 Foundation 的那两个类型：Linux 上没有它们，Core 在那边也要编得过。
    public static func cloud(isUbiquitous: Bool?, downloading: Downloading?) -> Cloud {
        guard isUbiquitous == true else { return .local }
        switch downloading {
        case .current, .downloaded:
            return .downloaded
        case .notDownloaded:
            return .notDownloaded
        case nil:
            return .unknown
        }
    }
}
