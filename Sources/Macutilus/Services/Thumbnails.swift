import AppKit
import QuickLookThumbnailing

final class ThumbnailCache: @unchecked Sendable {
    static let shared = ThumbnailCache()

    private let thumbnails = NSCache<NSString, NSImage>()
    private let icons = NSCache<NSString, NSImage>()

    init() {
        thumbnails.countLimit = 800
        icons.countLimit = 2000
    }

    func icon(for url: URL) -> NSImage {
        let key = url.path as NSString
        if let cached = icons.object(forKey: key) { return cached }
        let image = NSWorkspace.shared.icon(forFile: url.path)
        icons.setObject(image, forKey: key)
        return image
    }

    private func key(_ item: FileItem, _ size: CGFloat) -> NSString {
        "\(item.url.path)|\(Int(size))|\(item.modified?.timeIntervalSince1970 ?? 0)" as NSString
    }

    func cachedThumbnail(for item: FileItem, size: CGFloat) -> NSImage? {
        thumbnails.object(forKey: key(item, size))
    }

    func thumbnail(for item: FileItem, size: CGFloat, scale: CGFloat) async -> NSImage? {
        let cacheKey = key(item, size)
        if let cached = thumbnails.object(forKey: cacheKey) { return cached }
        let request = QLThumbnailGenerator.Request(
            fileAt: item.url, size: CGSize(width: size, height: size),
            scale: scale, representationTypes: .thumbnail)
        guard let representation = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request)
        else { return nil }
        let image = representation.nsImage
        thumbnails.setObject(image, forKey: cacheKey)
        return image
    }
}
