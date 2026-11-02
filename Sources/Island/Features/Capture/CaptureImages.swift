import AppKit
import ImageIO
import IslandCore

/// Image work for captures that runs off the main thread (stress test item 3: PNG encoding, the clipboard's TIFF and a
/// full size thumbnail decode all ran on main, stalling the island for a second or more on a large capture). Nothing
/// here touches AppKit state; callers hop back to the main actor to use the results.
enum CaptureImages {
    /// What a capture needs once taken: the PNG for the tray, the TIFF for the clipboard (when copying), and the card's
    /// thumbnail at the card's size.
    struct Prepared: Sendable {
        let png: Data
        let tiff: Data?
        let thumbnail: NSImage?
    }

    static func prepare(_ image: CGImage, pointSize: CGSize, tiff: Bool) -> Prepared? {
        guard let png = png(image, pointSize: pointSize) else { return nil }
        return Prepared(png: png, tiff: tiff ? NSBitmapImageRep(cgImage: image).tiffRepresentation : nil,
                        thumbnail: thumbnail(image))
    }

    /// PNG with the right point size, so a Retina capture opens at its real size.
    static func png(_ image: CGImage, pointSize: CGSize) -> Data? {
        let rep = NSBitmapImageRep(cgImage: image)
        rep.size = pointSize
        return rep.representation(using: .png, properties: [:])
    }

    static func tiff(fromPNG png: Data) -> Data? {
        NSBitmapImageRep(data: png)?.tiffRepresentation
    }

    /// `image` drawn at the card's thumbnail size (2x), never larger than it is.
    static func thumbnail(_ image: CGImage) -> NSImage? {
        let size = CaptureGeometry.thumbnailPixels(for: CGSize(width: image.width, height: image.height),
                                                   fitting: CaptureCardBody.thumbnailSize, scale: 2)
        guard size.width > 0, size.height > 0, let context = CGContext(
            data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(origin: .zero, size: size))
        guard let small = context.makeImage() else { return nil }
        return NSImage(cgImage: small, size: NSSize(width: size.width / 2, height: size.height / 2))
    }

    /// The image file at `url`, decoded straight to the card's thumbnail size.
    static func thumbnail(contentsOf url: URL) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: CaptureGeometry.thumbnailMaxPixel(fitting: CaptureCardBody.thumbnailSize,
                                                                                 scale: 2),
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: CGFloat(image.width) / 2, height: CGFloat(image.height) / 2))
    }
}
