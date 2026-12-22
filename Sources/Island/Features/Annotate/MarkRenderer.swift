import AppKit
import CoreImage
import IslandCore

extension MarkColor {
    var cgColor: CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }
    var nsColor: NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: a) }
}

/// Blur and pixelate results, one per mark (final review I-2: keyed by box too, they piled up on every drag frame).
final class EffectCache {
    private var cache: [UUID: (rect: CGRect, image: CGImage)] = [:]
    private let context = CIContext(options: [.useSoftwareRenderer: false])

    /// The blurred or pixelated pixels of `source` inside the mark's box, clamped to the image, and the rect (in points)
    /// they cover. With `preview` (while dragging) a mark that already has a result reuses it, drawn into the new box.
    func effect(for mark: Mark, source: CGImage, imageScale: CGFloat, imageSize: CGSize,
                preview: Bool = false) -> (image: CGImage, rect: CGRect)? {
        let box: CGRect
        let isBlur: Bool
        switch mark.shape {
        case .blur(let r): box = r; isBlur = true
        case .pixelate(let r): box = r; isBlur = false
        default: return nil
        }
        // Final review I-1: only the part on the image is used, and drawn where it came from.
        guard let rect = MarkGeometry.effectRect(box, imageSize: imageSize) else { return nil }
        if let cached = cache[mark.id], cached.rect == rect || preview { return (cached.image, rect) }
        let pixelRect = CGRect(x: rect.minX * imageScale, y: rect.minY * imageScale,
                               width: rect.width * imageScale, height: rect.height * imageScale).integral
            .intersection(CGRect(x: 0, y: 0, width: source.width, height: source.height))
        guard !pixelRect.isEmpty, let crop = source.cropping(to: pixelRect) else { return nil }
        // Only the pixels inside the box are ever used: nothing outside, and no mark above, leaks in.
        var input = CIImage(cgImage: crop)
        let extent = input.extent
        if isBlur {
            input = input.clampedToExtent().applyingGaussianBlur(sigma: Double(12 * imageScale)).cropped(to: extent)
        } else {
            let filter = CIFilter(name: "CIPixellate")!
            filter.setValue(input.clampedToExtent(), forKey: kCIInputImageKey)
            filter.setValue(MarkGeometry.pixelateBlock(for: rect) * imageScale, forKey: kCIInputScaleKey)
            filter.setValue(CIVector(x: extent.minX, y: extent.minY), forKey: kCIInputCenterKey)
            input = filter.outputImage!.cropped(to: extent)
        }
        guard let output = context.createCGImage(input, from: extent) else { return nil }
        // Drawn into exactly the pixels that were cropped, so nothing shifts by the rounding.
        let covered = CGRect(x: pixelRect.minX / imageScale, y: pixelRect.minY / imageScale,
                             width: pixelRect.width / imageScale, height: pixelRect.height / imageScale)
        cache[mark.id] = (covered, output)
        return (output, covered)
    }
}

/// Draws documents (spec "Marks"), the same way on screen and into the saved PNG.
enum MarkRenderer {
    // MARK: Text

    static func attributes(for style: TextStyle, color: MarkColor, size: CGFloat) -> [NSAttributedString.Key: Any] {
        let white = NSColor.white
        switch style {
        case .plain: return [.font: NSFont.systemFont(ofSize: size, weight: .semibold), .foregroundColor: color.nsColor]
        case .bold: return [.font: NSFont.systemFont(ofSize: size, weight: .heavy), .foregroundColor: color.nsColor]
        case .outlined:
            return [.font: NSFont.systemFont(ofSize: size, weight: .heavy), .foregroundColor: white,
                    .strokeColor: color.nsColor, .strokeWidth: -6]
        case .pill: return [.font: NSFont.systemFont(ofSize: size, weight: .bold), .foregroundColor: white]
        case .softPill: return [.font: NSFont.systemFont(ofSize: size, weight: .bold), .foregroundColor: color.nsColor]
        case .shadow:
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.6)
            shadow.shadowBlurRadius = 4
            shadow.shadowOffset = NSSize(width: 0, height: -1)
            return [.font: NSFont.systemFont(ofSize: size, weight: .bold), .foregroundColor: white, .shadow: shadow]
        case .mono:
            return [.font: NSFont.monospacedSystemFont(ofSize: size, weight: .medium), .foregroundColor: color.nsColor]
        }
    }

    static func textBounds(_ mark: Mark) -> CGRect {
        guard case .text(let origin, let string, let style) = mark.shape else { return .null }
        let size = NSAttributedString(string: string.isEmpty ? " " : string,
                                      attributes: attributes(for: style, color: mark.color, size: mark.width.textSize)).size()
        let pad = style.padding
        return CGRect(x: origin.x, y: origin.y, width: ceil(size.width) + 2 * pad.width,
                      height: ceil(size.height) + 2 * pad.height)
    }

    // MARK: Drawing

    /// `context` is in points, y down, with the image's top-left at the origin; the caller clips to what is shown.
    /// `hiding` skips one mark (the text being edited).
    static func draw(_ document: MarkDocument, image: CGImage, imageScale: CGFloat, in context: CGContext,
                     effects: EffectCache, hiding: UUID? = nil, previewEffects: Bool = false) {
        let full = CGRect(origin: .zero, size: document.imageSize)
        drawImage(image, in: full, context: context)
        let marks = document.drawOrder.filter { $0.id != hiding }
        let spotlights = marks.compactMap { mark -> CGRect? in
            if case .spotlight(let r) = mark.shape { return r }
            return nil
        }
        // Blurs and pixelates straight onto the image (a spotlight has no effect image), then the dim over them.
        for mark in marks where mark.shape.drawsUnderMarks {
            if let effect = effects.effect(for: mark, source: image, imageScale: imageScale,
                                           imageSize: document.imageSize, preview: previewEffects) {
                drawImage(effect.image, in: effect.rect, context: context)
            }
        }
        if !spotlights.isEmpty {
            context.saveGState()
            context.addRect(full)
            for rect in spotlights { context.addRect(rect) }
            context.setFillColor(CGColor(gray: 0, alpha: MarkGeometry.spotlightDim))
            context.fillPath(using: .evenOdd)
            context.restoreGState()
        }
        for mark in marks where !mark.shape.drawsUnderMarks { drawMark(mark, in: context) }
    }

    /// Draws a CGImage upright in a y-down context.
    static func drawImage(_ image: CGImage, in rect: CGRect, context: CGContext) {
        context.saveGState()
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(origin: .zero, size: rect.size))
        context.restoreGState()
    }

    static func drawMark(_ mark: Mark, in context: CGContext) {
        let width = mark.width.stroke
        context.saveGState()
        defer { context.restoreGState() }
        context.setStrokeColor(mark.color.cgColor)
        context.setFillColor(mark.color.cgColor)
        context.setLineWidth(width)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        switch mark.shape {
        case .arrow(let start, let end, let bend, let style):
            drawArrow(start: start, end: end, bend: bend, style: style, width: width, context: context)
        case .rectangle(let rect, let filled):
            let path = CGPath(roundedRect: rect, cornerWidth: 4, cornerHeight: 4, transform: nil)
            context.addPath(path)
            filled ? context.fillPath() : context.strokePath()
        case .ellipse(let rect):
            context.strokeEllipse(in: rect)
        case .line(let start, let end):
            context.move(to: start)
            context.addLine(to: end)
            context.strokePath()
        case .pencil(let points):
            strokePolyline(points, width: width, context: context)
        case .highlighter(let points):
            context.setBlendMode(.multiply)
            context.setAlpha(0.4)
            context.setLineWidth(width * 4)
            strokePolyline(points, width: width * 4, context: context)
        case .text(let origin, let string, let style):
            drawText(string, origin: origin, style: style, mark: mark, context: context)
        case .counter(let center, let number):
            let d = mark.width.counterDiameter
            context.fillEllipse(in: CGRect(x: center.x - d / 2, y: center.y - d / 2, width: d, height: d))
            let text = NSAttributedString(string: "\(number)", attributes: [
                .font: NSFont.systemFont(ofSize: d * 0.55, weight: .bold), .foregroundColor: NSColor.white,
            ])
            let size = text.size()
            withAppKit(context) { text.draw(at: CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2)) }
        case .spotlight, .blur, .pixelate:
            break
        }
    }

    private static func strokePolyline(_ points: [CGPoint], width w: CGFloat, context: CGContext) {
        guard let first = points.first else { return }
        if points.count == 1 {
            context.fillEllipse(in: CGRect(x: first.x - w / 2, y: first.y - w / 2, width: w, height: w))
            return
        }
        context.move(to: first)
        for point in points.dropFirst() { context.addLine(to: point) }
        context.strokePath()
    }

    private static func drawArrow(start: CGPoint, end: CGPoint, bend: CGPoint?, style: ArrowStyle, width: CGFloat,
                                  context: CGContext) {
        let head = 4 * width + 6
        let spread = CGFloat.pi * 28 / 180
        let into = bend ?? start
        let angle = atan2(end.y - into.y, end.x - into.x)
        func headPoints(at tip: CGPoint, angle: CGFloat) -> (CGPoint, CGPoint) {
            (CGPoint(x: tip.x - head * cos(angle - spread), y: tip.y - head * sin(angle - spread)),
             CGPoint(x: tip.x - head * cos(angle + spread), y: tip.y - head * sin(angle + spread)))
        }
        context.move(to: start)
        if let bend { context.addQuadCurve(to: end, control: bend) } else { context.addLine(to: end) }
        context.strokePath()
        let (left, right) = headPoints(at: end, angle: angle)
        if style == .ringed {
            context.move(to: end)
            context.addLine(to: left)
            context.addLine(to: right)
            context.closePath()
            context.fillPath()
            let ring = width * 1.5 + 3
            context.strokeEllipse(in: CGRect(x: start.x - ring, y: start.y - ring, width: ring * 2, height: ring * 2))
        } else {
            context.move(to: left)
            context.addLine(to: end)
            context.addLine(to: right)
            context.strokePath()
        }
        if style == .double {
            let back = atan2(start.y - end.y, start.x - end.x)
            let (l, r) = headPoints(at: start, angle: back)
            context.move(to: l)
            context.addLine(to: start)
            context.addLine(to: r)
            context.strokePath()
        }
    }

    private static func drawText(_ string: String, origin: CGPoint, style: TextStyle, mark: Mark, context: CGContext) {
        let bounds = textBounds(mark)
        if style == .pill || style == .softPill {
            var fill = mark.color
            if style == .softPill { fill.a = 0.15 }
            context.setFillColor(fill.cgColor)
            context.addPath(CGPath(roundedRect: bounds, cornerWidth: 7, cornerHeight: 7, transform: nil))
            context.fillPath()
        }
        let text = NSAttributedString(string: string, attributes: attributes(for: style, color: mark.color,
                                                                              size: mark.width.textSize))
        let pad = style.padding
        withAppKit(context) { text.draw(at: CGPoint(x: origin.x + pad.width, y: origin.y + pad.height)) }
    }

    /// AppKit text drawing into a y-down CGContext.
    private static func withAppKit(_ context: CGContext, _ body: () -> Void) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        body()
        NSGraphicsContext.restoreGraphicsState()
    }

    // MARK: Saving

    /// The document drawn at the capture's full pixel size, cropped, keeping transparency.
    static func render(_ document: MarkDocument, image: CGImage, imageScale: CGFloat) -> CGImage? {
        let canvas = document.canvasRect
        let width = Int((canvas.width * imageScale).rounded()), height = Int((canvas.height * imageScale).rounded())
        guard width > 0, height > 0, let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        // y down, in points, with the crop's top-left at the origin.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: imageScale, y: -imageScale)
        context.translateBy(x: -canvas.minX, y: -canvas.minY)
        draw(document, image: image, imageScale: imageScale, in: context, effects: EffectCache())
        return context.makeImage()
    }

    static func png(_ image: CGImage, pointSize: CGSize) -> Data? {
        let rep = NSBitmapImageRep(cgImage: image)
        rep.size = pointSize
        return rep.representation(using: .png, properties: [:])
    }

    /// One mark of every kind, for `annotate=sample` and `annotate=render`.
    static func sample(imageSize: CGSize) -> MarkDocument {
        var document = MarkDocument(imageSize: imageSize)
        let w = imageSize.width, h = imageSize.height
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: w * x, y: h * y) }
        func r(_ x: CGFloat, _ y: CGFloat, _ rw: CGFloat, _ rh: CGFloat) -> CGRect {
            CGRect(x: w * x, y: h * y, width: w * rw, height: h * rh)
        }
        let palette = MarkColor.palette
        document.add(Mark(shape: .spotlight(r(0.05, 0.05, 0.3, 0.25)), color: .red, width: .medium))
        document.add(Mark(shape: .blur(r(0.6, 0.05, 0.3, 0.12)), color: .red, width: .medium))
        document.add(Mark(shape: .pixelate(r(0.6, 0.2, 0.3, 0.12)), color: .red, width: .medium))
        document.add(Mark(shape: .arrow(start: p(0.1, 0.45), end: p(0.3, 0.4), bend: nil, style: .straight), color: palette[0], width: .medium))
        document.add(Mark(shape: .arrow(start: p(0.1, 0.55), end: p(0.3, 0.5), bend: nil, style: .ringed), color: palette[1], width: .medium))
        let start = p(0.1, 0.65), end = p(0.3, 0.6)
        document.add(Mark(shape: .arrow(start: start, end: end, bend: MarkGeometry.defaultBend(start: start, end: end), style: .curved),
                          color: palette[2], width: .medium))
        document.add(Mark(shape: .arrow(start: p(0.1, 0.75), end: p(0.3, 0.7), bend: nil, style: .double), color: palette[3], width: .medium))
        document.add(Mark(shape: .rectangle(r(0.4, 0.4, 0.15, 0.1), filled: false), color: palette[4], width: .medium))
        document.add(Mark(shape: .rectangle(r(0.4, 0.55, 0.15, 0.1), filled: true), color: palette[5], width: .medium))
        document.add(Mark(shape: .ellipse(r(0.6, 0.4, 0.15, 0.1)), color: palette[0], width: .thick))
        document.add(Mark(shape: .line(start: p(0.6, 0.6), end: p(0.75, 0.65)), color: palette[6], width: .thin))
        document.add(Mark(shape: .pencil(MarkGeometry.smoothed((0..<20).map { p(0.8 + CGFloat($0) / 200, 0.4 + sin(CGFloat($0) / 3) / 30) })),
                          color: palette[4], width: .medium))
        document.add(Mark(shape: .highlighter([p(0.8, 0.55), p(0.95, 0.55)]), color: palette[2], width: .medium))
        for (index, style) in TextStyle.allCases.enumerated() {
            document.add(Mark(shape: .text(origin: p(0.05 + CGFloat(index % 4) * 0.22, 0.8 + CGFloat(index / 4) * 0.08),
                                           string: style.title, style: style), color: palette[0], width: .medium))
        }
        for index in 0..<3 {
            document.add(Mark(shape: .counter(center: p(0.42 + CGFloat(index) * 0.05, 0.72), number: 0), color: palette[0], width: .medium))
        }
        return document
    }
}
