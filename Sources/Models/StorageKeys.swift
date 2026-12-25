import Foundation

/// 存进 `UserDefaults` 的键名。12-22 工程改名，键里的旧名一起换掉；
/// 已有安装里的值由 `migrateOldNames` 搬过来，记住的库、阅读记录和示例文档的播种标记都不丢。
enum StorageKeys {
    private static let oldPrefix = "markreader."
    private static let newPrefix = "reamd."

    /// 一次性迁移：把 `markreader.…` 的键搬到 `reamd.…`，搬完删掉旧的。
    /// 新键已经有值就不覆盖；没有旧键时什么都不做。
    static func migrateOldNames(_ defaults: UserDefaults = .standard) {
        let old = defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix(oldPrefix) }
        guard !old.isEmpty else { return }
        for key in old {
            let new = newPrefix + key.dropFirst(oldPrefix.count)
            if defaults.object(forKey: new) == nil, let value = defaults.object(forKey: key) {
                defaults.set(value, forKey: new)
            }
            defaults.removeObject(forKey: key)
        }
    }
}
