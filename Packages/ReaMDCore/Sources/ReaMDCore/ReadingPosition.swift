import Foundation

/// 读到的位置：落在哪个块上、在块里偏了多少。
public struct ReadingPosition: Codable, Hashable, Sendable {
    /// 认块的凭据：按内容认，不按第几块认，正文别处改几个字也不受影响。
    public struct Anchor: Codable, Hashable, Sendable {
        /// 块开头的一段文字：`plainText` 里连着的空白压成一个空格、去掉首尾空白后，前面的 20 个字符
        public let text: String
        /// 开头文字相同的块里它排第几个，从 0 起
        public let ordinal: Int

        public init(text: String, ordinal: Int) {
            self.text = text
            self.ordinal = ordinal
        }
    }

    /// 认的是哪个块
    public let anchor: Anchor
    /// 块的顶部离视口顶部多远，单位是点，往下为正
    public let offset: Double
    /// 整篇读过的比例，0 到 1
    public let fraction: Double
    public let savedAt: Date

    public init(anchor: Anchor, offset: Double, fraction: Double, savedAt: Date = Date()) {
        self.anchor = anchor
        self.offset = offset
        self.fraction = fraction
        self.savedAt = savedAt
    }
}

/// 一篇文档里每个块的锚点，按出现顺序。列表、引用、提示框这些容器自己算一个，里面的块也各算一个，
/// 次序和 `ParsedDocument.walk` 一致。
///
/// 文字没有内容的块（比如分割线）锚点文字是空的，靠序号区分。
public struct AnchorTable: Sendable {
    /// 锚点文字留几个字符
    static let textLength = 20
    /// 退一步认的时候，只比开头这么多个字符
    static let relaxedPrefixLength = 10
    /// 开头文字不足这么多个字符就不退一步：太短了，认错的风险大
    static let minimumRelaxedLength = 2

    private struct Entry: Sendable {
        let path: [Int]
        let anchor: ReadingPosition.Anchor
        /// 所在章节的标题在 `entries` 里的下标，前面没有标题是 `nil`
        let heading: Int?
    }

    /// 退一步认的时候用的键：开头文字的前几个字符加序号
    private struct RelaxedKey: Hashable {
        let prefix: String
        let ordinal: Int

        init(_ anchor: ReadingPosition.Anchor) {
            prefix = String(anchor.text.prefix(AnchorTable.relaxedPrefixLength))
            ordinal = anchor.ordinal
        }
    }

    private let entries: [Entry]
    private let indexByPath: [String: Int]
    private let indexByAnchor: [ReadingPosition.Anchor: Int]
    /// 同一个键有几个时留走读顺序里最前面的那个
    private let indexByRelaxedKey: [RelaxedKey: Int]

    public init(_ document: ParsedDocument) {
        var entries: [Entry] = []
        var seen: [String: Int] = [:]
        var heading: Int?
        document.walk { block, path in
            let text = Self.anchorText(block.plainText)
            let ordinal = seen[text, default: 0]
            seen[text] = ordinal + 1
            // 标题所在的章节就是它自己，所以先记下它将来的下标
            if case .heading = block { heading = entries.count }
            entries.append(Entry(
                path: path, anchor: .init(text: text, ordinal: ordinal), heading: heading))
        }
        self.entries = entries
        // 路径、文字加序号在文档里都是唯一的；万一重复了留第一个
        let indexed = entries.enumerated().map { ($0.offset, $0.element) }
        indexByPath = Dictionary(indexed.map { (BlockPath.id($1.path), $0) }, uniquingKeysWith: { first, _ in first })
        indexByAnchor = Dictionary(indexed.map { ($1.anchor, $0) }, uniquingKeysWith: { first, _ in first })
        indexByRelaxedKey = Dictionary(
            indexed.compactMap { $1.anchor.text.isEmpty ? nil : (RelaxedKey($1.anchor), $0) },
            uniquingKeysWith: { first, _ in first })
    }

    /// 这个路径上的块的锚点。
    public func anchor(for path: [Int]) -> ReadingPosition.Anchor? {
        indexByPath[BlockPath.id(path)].map { entries[$0].anchor }
    }

    /// 锚点对应的路径。先找开头文字完全一样、序号也一样的那个；找不到再退一步，找开头文字的前一半一样、序号一样的那个
    /// （那一块被改过几个字）。都没有返回 `nil`。
    public func path(for anchor: ReadingPosition.Anchor) -> [Int]? {
        if let exact = indexByAnchor[anchor] { return entries[exact].path }
        // 开头文字太短的不退一步
        guard anchor.text.count >= Self.minimumRelaxedLength else { return nil }
        return indexByRelaxedKey[RelaxedKey(anchor)].map { entries[$0].path }
    }

    /// 这个块所在的章节：按出现顺序，它前面离它最近的那个标题的路径；它自己是标题就是它自己。
    /// 前面没有标题是 `nil`。
    public func section(at path: [Int]) -> [Int]? {
        indexByPath[BlockPath.id(path)].flatMap { entries[$0].heading }.map { entries[$0].path }
    }

    /// `plainText` 压成一行：连着的空白（空格、制表、换行）压成一个空格，去掉首尾空白，只留前面的 20 个字符。
    static func anchorText(_ plainText: String) -> String {
        let collapsed = plainText.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return String(collapsed.prefix(textLength))
    }
}
