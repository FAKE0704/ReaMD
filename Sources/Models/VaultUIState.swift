import Foundation

/// 库首页的界面状态，按库分开记：文件树里展开着的文件夹（相对库根目录的路径）。
/// 和阅读记录一样按库根目录的路径认库：重启后回到同一个库，文件夹还展开着
/// （12-23 前端评审：原来只是视图的 @State，返回阅读页能留，重启全收起）。
struct VaultUIState: Codable, Equatable {
    var expanded: Set<String> = []

    /// 所有库的状态存在一处：键是库根目录的路径
    enum Store {
        private static let key = "reamd.expanded-folders.v1"

        static func load(_ defaults: UserDefaults, vault: String) -> VaultUIState {
            let states = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([String: VaultUIState].self, from: $0) }
            return states?[vault] ?? VaultUIState()
        }

        /// 存这一个库的，别的库不动。没有展开的文件夹就把这个库的记录去掉
        static func save(_ state: VaultUIState, vault: String, to defaults: UserDefaults) {
            var states = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([String: VaultUIState].self, from: $0) } ?? [:]
            if state.expanded.isEmpty { states.removeValue(forKey: vault) } else { states[vault] = state }
            if let data = try? JSONEncoder().encode(states) { defaults.set(data, forKey: key) }
        }
    }
}
