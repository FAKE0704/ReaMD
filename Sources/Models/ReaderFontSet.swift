import SwiftUI
import UIKit

/// 阅读正文的字体，一套 = 西文一族 + 中文一族。菜单里选，`reader.font` 存 id。
/// 标题跟正文同一族（12-22 用户定的：换字体连标题一起换），代码块保持等宽不跟。
///
/// 西文可以点名（Georgia、Iowan 这类），也可以走系统设计（圆体、衬线 New York）；
/// 中文点名宋体、楷体——iOS 上没有这两种系统字体，用的是随包带的子集
/// （思源宋体、霞鹜文楷，见 `EmbeddedFonts`）。探测一次、按 id 缓存。
struct ReaderFontSet: Identifiable, Equatable {
    let id: String
    /// 菜单里显示的名字
    let name: String
    /// 西文想要的族；nil = 直接用 `latinDesign`
    let latinFamily: String?
    /// 西文点名探测不到时的次序
    let latinFallbacks: [String]
    /// 全都探测不到时西文用的系统设计
    let latinDesign: Font.Design
    /// 中文想要的族；nil 或探测不到 = 系统默认（苹方）
    let cjkFamily: String?
    /// 中文的次序
    let cjkFallbacks: [String]

    /// 探测后的结果：真在场的族名；没探测到是 nil
    private struct Resolved {
        let latin: String?
        let cjk: String?
    }

    static let catalog: [ReaderFontSet] = [system, songti, kaiti, rounded, book]

    /// 系统：SF/苹方。标题也用这一族（不再特殊用圆体）
    static let system = ReaderFontSet(id: "system", name: String(localized: "默认"),
                                      latinFamily: nil, latinFallbacks: [], latinDesign: .default,
                                      cjkFamily: nil, cjkFallbacks: [])
    /// 宋体正文，中文用随包的思源宋体子集，西文 Georgia
    static let songti = ReaderFontSet(id: "songti", name: String(localized: "宋体"),
                                      latinFamily: "Georgia", latinFallbacks: ["New York", "Baskerville"], latinDesign: .serif,
                                      cjkFamily: "Noto Serif SC", cjkFallbacks: [])
    /// 楷体正文，中文用随包的霞鹜文楷子集，西文 Georgia
    static let kaiti = ReaderFontSet(id: "kaiti", name: String(localized: "楷体"),
                                     latinFamily: "Georgia", latinFallbacks: ["New York", "Baskerville"], latinDesign: .serif,
                                     cjkFamily: "LXGW WenKai", cjkFallbacks: [])
    /// 圆体：西文 SF Rounded；系统没有中文圆体，中文落回苹方
    static let rounded = ReaderFontSet(id: "rounded", name: String(localized: "圆体"),
                                       latinFamily: nil, latinFallbacks: [], latinDesign: .rounded,
                                       cjkFamily: nil, cjkFallbacks: [])
    /// 书籍：西文 Iowan Old Style（比 Georgia 更圆的书卷气）+ 思源宋体中文（和宋体同一份子集）
    static let book = ReaderFontSet(id: "book", name: String(localized: "书卷"),
                                    latinFamily: "Iowan Old Style", latinFallbacks: ["Georgia", "Palatino"], latinDesign: .serif,
                                    cjkFamily: "Noto Serif SC", cjkFallbacks: [])

    /// 按 id 取一套；存的 id 认不出（删版）就回默认
    static func set(id: String) -> ReaderFontSet {
        catalog.first { $0.id == id } ?? system
    }

    // MARK: 探测

    private static var cache: [String: Resolved] = [:]

    private static func resolved(_ set: ReaderFontSet) -> Resolved {
        if let hit = cache[set.id] { return hit }
        let r = Resolved(latin: probe(set.latinFamily, set.latinFallbacks),
                         cjk: probe(set.cjkFamily, set.cjkFallbacks))
        cache[set.id] = r
        return r
    }

    /// 逐个问系统这一族在不在；返回第一个在场的
    private static func probe(_ primary: String?, _ fallbacks: [String]) -> String? {
        for family in [primary].compactMap({ $0 }) + fallbacks where familyExists(family) {
            return family
        }
        return nil
    }

    /// 系统里真有这一族？`fontNames(forFamilyName:)` 查到以后再核对族名，
    /// 防 CoreText 的模糊替换把要不到的族悄悄顶上来
    private static func familyExists(_ name: String) -> Bool {
        let names = UIFont.fontNames(forFamilyName: name)
        guard let first = names.first,
              let family = UIFont(name: first, size: 10)?.fontDescriptor.object(forKey: .family) as? String else { return false }
        return family.lowercased() == name.lowercased()
    }

    // MARK: 造字体

    /// 一段文字用的字体。中文段落不给斜体（中文没有斜体，硬斜是假斜，阅读器不这么排）。
    /// 这里给的字号都是阅读页自己算好的（随系统字号档缩放），custom 字体不用再相对什么缩放
    func font(cjk: Bool, size: CGFloat, weight: Font.Weight, italic: Bool) -> Font {
        let r = Self.resolved(self)
        if cjk {
            if let family = r.cjk { return Font.custom(family, size: size).weight(weight) }
            return Font.system(size: size, weight: weight, design: .default)
        }
        var base: Font
        if let family = r.latin {
            base = Font.custom(family, size: size)
        } else {
            base = Font.system(size: size, weight: weight, design: latinDesign)
        }
        if italic { base = base.italic() }
        return base.weight(weight)
    }

    // MARK: 按文字分段

    /// 一整条字符串按「中文/其它」分段配好字体，给只有纯字符串的地方用
    /// （提示框标题、预览卡的笔记名这类；正文和标题走 `InlineText` 的逐节点分段）。
    /// 一整条 `Text` 只挂得上一个字体，混排的串里西文段落会用到中文族自带的拉丁字形——这些地方够用。
    func attributed(_ string: String, size: CGFloat, weight: Font.Weight = .regular) -> AttributedString {
        var out = AttributedString()
        for segment in Self.segments(of: string) {
            var piece = AttributedString(segment.text)
            piece.font = font(cjk: segment.cjk, size: size, weight: weight, italic: false)
            out += piece
        }
        return out
    }

    /// 把一段文字按「中文 / 其它」切开，中文用中文那一族、其它用西文那一族。
    /// 按字素簇（Character）分，不会把 emoji 这类多标量组合撕开；簇的归属看它第一个标量。
    static func segments(of string: String) -> [(text: String, cjk: Bool)] {
        var out: [(text: String, cjk: Bool)] = []
        var current = ""
        var currentCJK = false
        for character in string {
            let cjk = Self.isCJK(character)
            if !current.isEmpty, cjk != currentCJK {
                out.append((current, currentCJK))
                current = ""
            }
            currentCJK = cjk
            current.append(character)
        }
        if !current.isEmpty { out.append((current, currentCJK)) }
        return out
    }

    /// 这个字素簇要不要用中文字体排。汉字、假名、谚文，加中文标点（全角形式、CJK 符号块）
    private static func isCJK(_ character: Character) -> Bool {
        guard let scalar = character.unicodeScalars.first else { return false }
        switch scalar.value {
        case 0x1100...0x11FF, 0x2E80...0x303F, 0x3040...0x31FF, 0x3130...0x318F,
             0x3400...0x4DBF, 0x4E00...0x9FFF, 0xA960...0xA97F, 0xAC00...0xD7FF,
             0xF900...0xFAFF, 0xFF00...0xFFEF, 0x20000...0x2FA1F:
            return true
        default:
            return false
        }
    }
}
