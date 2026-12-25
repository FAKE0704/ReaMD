import CoreText
import Foundation

/// 随 App 带的中文字体（子集化的思源宋体、霞鹜文楷，文件在 `Sources/Resources/Fonts/`）。
///
/// iOS 上没有系统的宋体、楷体（2026-12-22 实测：86 个字体族里中文只有苹方），阅读字体里的中文族
/// 全靠这两份。启动时注册进本进程，`ReaderFontSet` 的探测才会命中。宋体和书卷两套共用思源宋体，
/// 楷体用霞鹜文楷；圆体的中文按设计就是苹方（iOS 没有中文圆体），不带字体文件。
///
/// 子集只收 GB2312 全部汉字加常用标点和全角符号：生僻字不在子集里，回落到苹方显示。
/// 怎么再生成这两份子集，见 `scripts/make-cjk-fonts.py`。
enum EmbeddedFonts {
    /// 把包里带的字体注册进进程。注册过的字体对 `UIFont`、`Font.custom` 都可见。
    /// 每次启动都跑：进程作用域，不落盘，也不影响别的 App。
    /// 注册不了的（文件损坏、格式不认）记日志后跳过——探测会落回系统字体，阅读不至于断。
    static func register() {
        for ext in ["otf", "ttf"] {
            for case let url in Bundle.main.urls(forResourcesWithExtension: ext, subdirectory: nil) ?? [] {
                var error: Unmanaged<CFError>?
                guard CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error) else {
                    let reason = error?.takeRetainedValue().localizedDescription ?? "未知原因"
                    print("注册随包字体失败 \(url.lastPathComponent)：\(reason)")
                    continue
                }
            }
        }
    }
}
