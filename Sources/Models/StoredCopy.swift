import Foundation

/// 别的 app 分享进来的文件，app 自己存的那一份。
///
/// 系统替别的 app 转交文件时（微信、Safari 下载、AirDrop 里选「用 ReaMD 打开」），先把它放进 app 的 Inbox，
/// 或者临时目录里：这是一份副本，原文件不归我们，Inbox 里的也得由 app 自己搬走。
/// 从文件 App 里打开的不走这条路，送来的是原文件的地址（见 `IncomingDocuments.receive`）。
enum StoredCopy {
    /// 送进来的这个地址是不是转交进来的一份副本
    static func isDelivered(_ url: URL) -> Bool {
        let path = url.resolvingSymlinksInPath().path
        return [inbox, FileManager.default.temporaryDirectory]
            .contains { path.hasPrefix($0.resolvingSymlinksInPath().path + "/") }
    }

    /// 转交进来的文件都先放在这里
    private static var inbox: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Inbox", isDirectory: true)
    }

    /// 把转交进来的那一份搬进 Documents 存起来。`name` 是书库里显示的名字，也就是原来的文件名；
    /// Documents 里已经有同名的文件时，存下来的那份在文件名后面加序号。
    /// 搬不动、也复制不了（文件已经不在了）返回 nil。
    static func adopt(_ delivered: URL) -> (file: URL, name: String)? {
        let original = delivered.deletingPathExtension().lastPathComponent
        let name = original.isEmpty ? String(localized: "未命名") : original
        let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let ext = delivered.pathExtension.isEmpty ? "md" : delivered.pathExtension
        var target = directory.appendingPathComponent("\(name).\(ext)")
        var serial = 2
        while FileManager.default.fileExists(atPath: target.path) {
            target = directory.appendingPathComponent("\(name) \(serial).\(ext)")
            serial += 1
        }
        do {
            try FileManager.default.moveItem(at: delivered, to: target)
        } catch {
            do { try FileManager.default.copyItem(at: delivered, to: target) } catch { return nil }
            try? FileManager.default.removeItem(at: delivered)
        }
        return (target, name)
    }
}
