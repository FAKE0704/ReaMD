import SafariServices
import SwiftUI

/// 要在站内打开的一个网页。
///
/// 只认 http 和 https。别的地址（邮件、电话，`file://`、`obsidian://` 这些）由调用方交给系统去打开，
/// 这是有意的：那是笔记里写明的地址，用户点了才打开；ReaMD 自己不读它，也不往库里写任何东西。
struct ExternalLink: Identifiable {
    let url: URL
    var id: String { url.absoluteString }

    /// 这个地址能不能站内打开：http 和 https 能；别的（邮件、电话、别的 app 的地址）交给系统
    init?(_ url: URL) {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        self.url = url
    }
}

/// 站内打开网页：关掉就回到原文，不离开 app。
struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let controller = SFSafariViewController(url: url)
        controller.dismissButtonStyle = .close
        return controller
    }

    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}
