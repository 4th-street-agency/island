import AppKit
import IslandCore

/// Opens editors for tray items and saves them back (Task 9 completes it).
@MainActor
final class AnnotateFeature {
    let tray: TrayFeature
    let capture: CaptureFeature

    init(tray: TrayFeature, capture: CaptureFeature) {
        self.tray = tray
        self.capture = capture
    }

    /// The newest capture in the tray, its image and its scale (pixels per point).
    func newestCapture() -> (TrayItem, CGImage, CGFloat, CGSize)? {
        guard let item = tray.items.first(where: { $0.kind == .image }),
              let url = tray.fileURL(for: item) else { return nil }
        return load(url).map { (item, $0.0, $0.1, $0.2) }
    }

    /// The image at `url`, its scale and its size in points.
    func load(_ url: URL) -> (CGImage, CGFloat, CGSize)? {
        guard let rep = NSImageRep(contentsOf: url) as? NSBitmapImageRep, let image = rep.cgImage else { return nil }
        let points = rep.size.width > 0 ? rep.size : CGSize(width: rep.pixelsWide, height: rep.pixelsHigh)
        return (image, CGFloat(rep.pixelsWide) / points.width, points)
    }

    func renderSample() {
        guard let (_, image, scale, size) = newestCapture(),
              let rendered = MarkRenderer.render(MarkRenderer.sample(imageSize: size), image: image, imageScale: scale),
              let png = MarkRenderer.png(rendered, pointSize: size) else { return }
        try? png.write(to: IslandPaths.support().appendingPathComponent("annotate-sample.png"))
    }
}
