import ImageIO
import PhotosUI
import SwiftUI
import UIKit

/// 元画像をUIImageに展開せず、向きを適用した縮小画像だけを背景として保持する。
enum ShareCardPhotoLoader {
    enum LoadError: Error {
        case unreadableImage
    }

    static func load(_ item: PhotosPickerItem) async throws -> UIImage {
        try Task.checkCancellation()
        guard let data = try await item.loadTransferable(type: Data.self) else {
            throw LoadError.unreadableImage
        }
        try Task.checkCancellation()
        let thumbnail = try await decode(data, cardSize: ShareCardSize.story.pixelSize)
        try Task.checkCancellation()
        return UIImage(cgImage: thumbnail)
    }

    /// 16:9の横写真は縦1920pxに必要な解像度を保つ。極端なパノラマは、背景を4枚持つため長辺を制限する。
    nonisolated static func maximumDimension(size: CGSize, cardSize: CGSize) -> Int {
        let scale = min(1, max(cardSize.width / size.width, cardSize.height / size.height))
        return Int(min(3_840, ceil(max(size.width, size.height) * scale)))
    }

    @concurrent
    static func decode(_ data: Data, cardSize: CGSize) async throws -> CGImage {
        try Task.checkCancellation()
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options),
              let metadata = CGImageSourceCopyPropertiesAtIndex(source, 0, options) as? [CFString: Any],
              let width = metadata[kCGImagePropertyPixelWidth] as? Int, width > 0,
              let height = metadata[kCGImagePropertyPixelHeight] as? Int, height > 0 else {
            throw LoadError.unreadableImage
        }
        let orientation = metadata[kCGImagePropertyOrientation] as? Int ?? 1
        let swapsAxes = (5...8).contains(orientation)
        let size = CGSize(width: swapsAxes ? height : width, height: swapsAxes ? width : height)
        let limit = maximumDimension(size: size, cardSize: cardSize)
        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: limit
        ]
        try Task.checkCancellation()
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary),
              max(image.width, image.height) <= limit else {
            // 縮小に失敗しても、巨大な元画像を代わりに保持しない。
            throw LoadError.unreadableImage
        }
        return image
    }
}
