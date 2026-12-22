import Foundation
import ImageIO
import UIKit

/// 本地图片的解码缓存：后台读文件、解码，顺带把大图缩到不超过 `maxPixelWidth` 像素；
/// 结果留在 NSCache 里，重绘时不重读、不解码。
/// 图按 1 倍率给：一个像素当一个点（见 `MarkdownImage`）。
final class LocalImageCache: @unchecked Sendable {
    static let shared = LocalImageCache()

    /// 解码后最长边的像素上限：栏宽最多 760pt，2 倍屏也够用
    private static let maxPixelWidth: CGFloat = 1600
    /// 缓存总预算（字节）
    private static let totalCostLimit = 128 << 20

    private let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = LocalImageCache.totalCostLimit
        return cache
    }()

    func cached(at url: URL) -> UIImage? {
        cache.object(forKey: Self.key(url))
    }

    /// 命中直接返回；否则后台解码
    func image(at url: URL) async -> UIImage? {
        let key = Self.key(url)
        if let hit = cache.object(forKey: key) { return hit }
        let image = await Task.detached(priority: .userInitiated) {
            Self.decode(url, maxPixelWidth: Self.maxPixelWidth)
        }.value
        if let image {
            cache.setObject(image, forKey: key, cost: Self.cost(of: image))
        }
        return image
    }

    /// 键里带上修改时间，文件换了不会拿到旧图
    private static func key(_ url: URL) -> NSString {
        let values = try? url.resourceValues(forKeys: [.contentModificationDateKey])
        let modified = values?.contentModificationDate?.timeIntervalSince1970 ?? 0
        return "\(url.path)|\(modified)" as NSString
    }

    private static func cost(of image: UIImage) -> Int {
        guard let cgImage = image.cgImage else { return 1 }
        return cgImage.bytesPerRow * cgImage.height
    }

    /// ImageIO 直接解出缩放后的位图并立即解码，避开主线程上首次绘制时的解码
    private static func decode(_ url: URL, maxPixelWidth: CGFloat) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelWidth,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return UIImage(contentsOfFile: url.path)
        }
        return UIImage(cgImage: cgImage)
    }
}
