import MarkReaderCore
import SwiftUI

/// 点了指向别的笔记的链接以后弹出来的预览（见 `NotePreviewCard`）
struct NotePreview: Equatable {
    let link: VaultIndex.Link
    /// 链接里写的目标，原样；`occurrence` 是哪一个链接（见 `InlineText.wikiURL`）。再点到同一个链接就是「再点一下」
    let target: String
    let occurrence: String?
    /// 手指按在哪儿，窗口坐标；不知道是 nil
    var spot: CGPoint?
    /// 弹出来的时候手指按过正文几次（`TouchTrail.count`）：预览开着的时候没再按过，换目标就留在原处
    var touch: Int
}

/// 点了指向别的笔记的链接，先弹出来的预览：标着是哪篇，正文给看个开头，再长就在里面滚着看。
/// 再点一下那个链接，或者点「打开笔记」，才真的跳过去。放在哪儿见 `NotePreviewPlacement`。
struct NotePreviewCard: View {
    let link: VaultIndex.Link
    let style: ReaderStyle
    let open: () -> Void
    let close: () -> Void

    /// 预览里最多排几块：很长的笔记不用为了看一眼把整篇都排出来
    private static let blockLimit = 60

    /// 预览的正文。排两遍：`ViewThatFits` 先看整段放不放得下，放得下就照它的高度放，放不下再换成能滚的那一份
    private var note: some View {
        NoteSectionView(link: link, style: style, limit: Self.blockLimit)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
    }

    var body: some View {
        let theme = style.theme
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: "doc.text")
                    .font(.system(size: style.fontSize))
                    .foregroundStyle(theme.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(link.note.name)
                        .font(style.fontSet.font(cjk: false, size: style.fontSize, weight: .semibold, italic: false))
                        .foregroundStyle(theme.foreground)
                        .lineLimit(2)
                    if let detail = Self.detail(of: link) {
                        Text(detail)
                            .font(style.fontSet.font(cjk: false, size: style.smallSize, weight: .regular, italic: false))
                            .foregroundStyle(theme.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.system(size: style.smallSize, weight: .semibold))
                        .foregroundStyle(theme.secondary)
                        .frame(width: 34, height: 34)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(localized: "关闭预览"))
                .accessibilityIdentifier("close-preview")
            }
            .padding(.leading, 14)
            .padding(.trailing, 6)
            .padding(.vertical, 8)
            divider(theme)
            // 正文短就照它的高度放，长了在这块里滚。不靠量高度：滚动区高度是 0 的时候不排内容，量不到
            ViewThatFits(in: .vertical) {
                note.fixedSize(horizontal: false, vertical: true)
                ScrollView { note }
            }
            divider(theme)
            Button(action: open) {
                Label("打开笔记", systemImage: "arrow.up.forward.app")
                    .font(.system(size: style.fontSize, weight: .medium))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(theme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain)
            .foregroundStyle(theme.accent)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .accessibilityIdentifier("open-preview")
        }
        .background(theme.codeBackground)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(theme.secondary.opacity(0.2)))
        .shadow(color: .black.opacity(theme.isDark ? 0.6 : 0.25), radius: 22, y: 10)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityIdentifier("note-preview")
    }

    private func divider(_ theme: ReadingTheme) -> some View {
        Divider().overlay(theme.secondary.opacity(0.15))
    }

    /// 标题下面那一行：笔记所在的文件夹；链接带标题的话再接上标题。在库根目录、又不带标题就不写
    private static func detail(of link: VaultIndex.Link) -> String? {
        let parts = [link.note.folder, link.heading].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// 预览贴着点的那一处放，不盖住点的那个链接：点在上半屏就放在它下面，点在下半屏就放在它上面。
/// 不知道点在哪儿（没有触摸，比如用辅助功能点的）就贴着底边。
struct NotePreviewPlacement<Content: View>: View {
    /// 手指按下的地方，窗口坐标；不知道是 nil
    let spot: CGPoint?
    @ViewBuilder let content: () -> Content

    var body: some View {
        GeometryReader { g in
            let size = g.size
            let origin = g.frame(in: .global)
            let width = min(size.width - 24, 440)
            let height = min(360, size.height * 0.45)
            let point = spot.map { CGPoint(x: $0.x - origin.minX, y: $0.y - origin.minY) }
            // 点在上半屏就放在点的下面；不知道点在哪儿就贴着底边
            let below = point.map { $0.y < size.height / 2 } ?? false
            // 水平方向居中在点上，屏幕不够就靠边
            let leading = min(max((point?.x ?? size.width / 2) - width / 2, 12), size.width - 12 - width)
            let insets = Self.insets(point: point, below: below, size: size, height: height)
            content()
                .frame(width: width)
                .frame(maxHeight: height)
                .padding(.leading, leading)
                .padding(.top, insets.top)
                .padding(.bottom, insets.bottom)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: below ? .topLeading : .bottomLeading)
        }
    }

    /// 卡片上下各留多少空：卡片的边离点的那个链接 14 点，放不下就贴边
    private static func insets(point: CGPoint?, below: Bool, size: CGSize, height: CGFloat) -> (top: CGFloat, bottom: CGFloat) {
        if let point, below {
            return (min(point.y + 14, size.height - height - 8), 0)
        }
        return (0, size.height - (point.map { max($0.y - 14, height + 8) } ?? size.height - 8))
    }
}
