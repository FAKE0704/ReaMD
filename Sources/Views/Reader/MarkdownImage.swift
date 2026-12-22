import SwiftUI
import UIKit

/// 图片：像素就当点，和 Obsidian 一样——287 像素宽的图就是 287 点宽，不放大也不缩小；
/// 比栏宽宽的等比缩到栏宽。`![[图片|300]]` 指定了尺寸的按它来，仍不超过栏宽。
/// alt 不像机器填的时当图注放在下面。远程图交给 AsyncImage；找不到文件显示占位和文件名。
struct MarkdownImage: View {
    let source: ImageSource
    let alt: String
    let style: ReaderStyle
    /// `![[图片|300]]`、`|300x200` 里写的尺寸
    var limit: CGSize? = nil
    /// 点一下全屏查看；只有阅读页提供
    @Environment(\.showImage) private var showImage
    /// 本地图片：后台解码后放到这里
    @State private var localImage: UIImage?
    /// 文件在、但解不出图
    @State private var undecodable = false

    init(source: ImageSource, alt: String, style: ReaderStyle, limit: CGSize? = nil) {
        self.source = source
        self.alt = alt
        self.style = style
        self.limit = limit
        // 命中缓存时第一帧就有图，不闪占位
        if case .file(let url) = source { _localImage = State(initialValue: LocalImageCache.shared.cached(at: url)) }
    }

    var body: some View {
        // 图和图注在整栏里左右居中（创始人 12-21 要求，不再像 Obsidian 一样靠左）
        VStack(alignment: .center, spacing: 6) {
            picture
                .frame(maxWidth: .infinity)
            if let caption {
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(style.theme.secondary)
            }
        }
    }

    /// 辅助功能里叫它 alt，不像图注就叫文件名
    private var label: String { caption ?? source.name }

    private var imageID: String { "image " + source.name }

    private var missingID: String { "missing-image " + source.name }

    @ViewBuilder private var picture: some View {
        if undecodable {
            missing
        } else {
            switch source {
            case .file(let url):
                if let localImage {
                    fitted(Image(uiImage: localImage))
                        .onTapGesture { showImage?(.uiImage(localImage)) }
                } else {
                    placeholder
                        .task(id: url) {
                            localImage = await LocalImageCache.shared.image(at: url)
                            if localImage == nil { undecodable = true }
                        }
                }
            case .remote(let url):
                remote(url)
            case .missing:
                missing
            }
        }
    }

    /// 找不到图片：占位框里写文件名
    private var missing: some View {
        AttachmentPlaceholder(icon: "photo.badge.exclamationmark", title: String(localized: "找不到图片"), detail: source.name, style: style)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(source.name)
            .accessibilityIdentifier(missingID)
    }

    private func remote(_ url: URL) -> some View {
        // `scale` 取默认的 1，远程图也是一个像素当一个点
        AsyncImage(url: url) { phase in
            if let image = phase.image {
                fitted(image)
                    .onTapGesture { showImage?(.image(image)) }
            } else if phase.error != nil {
                missing
            } else {
                ProgressView().frame(minHeight: 120)
            }
        }
    }

    private func fitted(_ image: Image) -> some View {
        ImageFittingLayout(limit: limit) {
            image.resizable().scaledToFit()
        }
        .clipShape(RoundedRectangle(cornerRadius: 10))
        // 标在画出来的图上：它的大小就是图的大小
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityIdentifier(imageID)
    }

    private var placeholder: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(.quaternary.opacity(0.5))
        }
        .frame(minHeight: 120)
    }

    // MARK: - 图注

    private static let fileNamePattern = try? NSRegularExpression(
        pattern: #"^\S+\.(png|jpe?g|gif|webp|svg|heic)$"#, options: .caseInsensitive)

    /// alt 当图注的条件：非空，且不像机器填上去的——
    /// 像文件名或路径的（`照片.png`）、和图片的文件名一样或只差扩展名的（`![1739331137848](1739331137848.png)`）、
    /// 一个字母都没有的（纯数字的编号、时间戳）。这些只留在辅助功能的名字里，不显示出来。
    var caption: String? {
        let text = alt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        if Self.fileNamePattern?.firstMatch(in: text, options: [], range: range) != nil { return nil }
        let names = [source.name, (source.name as NSString).deletingPathExtension]
        if names.contains(where: { text.caseInsensitiveCompare($0) == .orderedSame }) { return nil }
        if text.unicodeScalars.allSatisfy({ !CharacterSet.letters.contains($0) }) { return nil }
        return text
    }
}

private extension ImageSource {
    var isMissing: Bool {
        if case .missing = self { return true }
        return false
    }
}

/// 图片的尺寸规则：本来的点尺寸不超栏宽、也不超 `limit` 就按原尺寸，超过就等比缩进去，高度随比例。
struct ImageFittingLayout: Layout {
    /// `![[图片|300]]` 里写的尺寸；nil 就只有栏宽这一条限制
    var limit: CGSize? = nil

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let natural = subviews[0].sizeThatFits(.unspecified)
        guard natural.width > 0, natural.height > 0 else { return natural }
        var size = natural
        if let limit {
            let scale = min(limit.width / natural.width, limit.height / natural.height)
            size = CGSize(width: natural.width * scale, height: natural.height * scale)
        }
        if let width = proposal.width, width > 0, size.width > width {
            size = CGSize(width: width, height: size.height * width / size.width)
        }
        return size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.minY), proposal: ProposedViewSize(bounds.size))
    }
}
