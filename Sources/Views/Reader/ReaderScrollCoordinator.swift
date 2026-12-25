import ReaMDCore
import SwiftUI

/// 滚动协调：大纲、搜索、页内链接、进度恢复都把目标交给它，
/// 滚动区监听 `pending`，用 ScrollViewReader 执行跳转后把它清空。
@Observable
final class ReaderScrollCoordinator {
    /// 待处理的跳转
    var pending: Request?
    /// 每来一个新请求、或者读者一动手就加一。回到记下的位置时后面还要对几次（见 `ReaderView.settle`），
    /// 对号发现变了就收手，免得把刚跳到别处的正文拽回来。
    private(set) var requestID = 0
    /// 要直接滚到正文坐标里的某一点（见 `jump(to:)`）。每次是一个新的请求。
    private(set) var jump: Jump?
    /// 滚动区当前的位置、内容高度和可视高度。只有进度标签和存进度时读它们，
    /// 所以滚动时不会让阅读页重算屏幕上的正文。
    var offset: CGFloat = 0
    var contentHeight: CGFloat = 0
    var viewportHeight: CGFloat = 0
    /// 文档自己的一级标题在正文坐标里的下沿（见 `OwnTitleFrame`）；没有、还没量出来是 0。导航栏的标题看它
    var ownTitleBottom: CGFloat = 0

    enum Request: Equatable {
        /// 滚到某个块
        case block(ScrollTarget)
        /// 回到记下的阅读位置：先到那一块，再挪到块里的那个点
        case position(ReadingPosition)
    }

    struct Jump: Equatable {
        let y: CGFloat
        private let token = UUID()
    }

    /// 请求滚到某个块。`path` 是 Core 的 `BlockPath` 路径（顶层块下标起）。
    func scroll(to path: [Int], anchor: UnitPoint = .top) {
        requestID += 1
        pending = .block(ScrollTarget(path: path, anchor: anchor))
    }

    /// 请求回到记下的阅读位置
    func restore(_ position: ReadingPosition) {
        requestID += 1
        pending = .position(position)
    }

    /// 读者自己动了：进行中的跳转都不再往后对
    func interrupt() {
        requestID += 1
    }

    /// 请求直接滚到正文坐标里的某一点。iOS 18 起才有接口执行它；更早的系统上没有反应。
    func jump(to y: CGFloat) {
        jump = Jump(y: y)
    }
}

struct ScrollTarget: Equatable {
    let path: [Int]
    let anchor: UnitPoint

    /// 这个块所在的顶层块（路径的第一个元素）
    var root: [Int] { Array(path.prefix(1)) }
}

extension BlockPath {
    /// `id(_:)` 的逆运算；不是它写出来的格式时是 nil
    static func path(from id: String) -> [Int]? {
        var path: [Int] = []
        for part in id.split(separator: ".", omittingEmptySubsequences: false) {
            guard let index = Int(part) else { return nil }
            path.append(index)
        }
        return path
    }
}

extension ParsedDocument {
    /// `BlockPath` 路径在文档里是否指向一个真实存在的块
    func contains(path: [Int]) -> Bool {
        Self.block(at: path, in: blocks) != nil
    }

    /// 按路径逐级下探：引用、提示框直接数到里面的块，列表多数一层项
    private static func block(at path: [Int], in blocks: [MarkdownBlock]) -> MarkdownBlock? {
        guard let index = path.first, blocks.indices.contains(index) else { return nil }
        let found = blocks[index]
        let rest = Array(path.dropFirst())
        switch found {
        case .quote(let children):
            return rest.isEmpty ? found : block(at: rest, in: children)
        case .callout(let callout):
            // 提示框和引用一样，直接数到里面的块
            return rest.isEmpty ? found : block(at: rest, in: callout.children)
        case .list(_, _, let items):
            // 路径只到列表本身也算；再往下是「项下标、块下标」
            guard let item = rest.first else { return found }
            guard items.indices.contains(item) else { return nil }
            return block(at: Array(rest.dropFirst()), in: items[item].blocks)
        default:
            return rest.isEmpty ? found : nil
        }
    }
}
