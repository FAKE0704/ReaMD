import Foundation
import MarkReaderCore
import Observation
import SwiftUI

/// 阅读页的一站：哪篇笔记，打开时落到哪个标题。
struct ReaderStop: Hashable {
    let note: VaultNote
    /// `[[笔记#标题]]` 跳过来时要落到的标题；从列表点开时是 `nil`
    var heading: String? = nil
}

/// 库首页的导航栈：读过的笔记一篇篇压上去。从列表点开、点双链跳转都往这里压，返回键就回到上一篇。
@MainActor
@Observable
final class VaultNavigation {
    var path: [ReaderStop] = []

    func push(_ stop: ReaderStop) {
        path.append(stop)
    }
}

/// 阅读页里点双链时用它打开另一篇笔记。只有库首页下的阅读页才有；别处的阅读页拿到的是 `nil`。
struct OpenNoteAction {
    let push: @MainActor (ReaderStop) -> Void

    @MainActor func callAsFunction(_ stop: ReaderStop) { push(stop) }
}

private struct OpenNoteKey: EnvironmentKey {
    static let defaultValue: OpenNoteAction? = nil
}

extension EnvironmentValues {
    var openNote: OpenNoteAction? {
        get { self[OpenNoteKey.self] }
        set { self[OpenNoteKey.self] = newValue }
    }
}
