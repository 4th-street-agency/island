// Finds the paper margin and ruled frame lines around an engraving, so conversion can crop to the art itself.
// Prints the content box as fractions of the image: left top right bottom (each the share cut from that side).
// Usage: swift scripts/break-art/border.swift [--self-test] <image>
import CoreGraphics
import Foundation
import ImageIO

/// A line of pixels is plain (paper, or a ruled line) when its brightness barely varies along it.
func isPlain(_ values: ArraySlice<Double>) -> Bool {
    let mean = values.reduce(0, +) / Double(values.count)
    let variance = values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count)
    return variance.squareRoot() < 0.06
}

/// How many lines from the start are margin: everything before the first run of 6 textured lines.
func inset(_ lines: [ArraySlice<Double>]) -> Int {
    var run = 0
    for (index, line) in lines.enumerated() {
        if isPlain(line) { run = 0 } else {
            run += 1
            if run == 6 { return index - 5 }
        }
    }
    return 0
}

func box(_ image: CGImage) -> [Double] {
    let w = 550, h = 307
    var pixels = [UInt8](repeating: 0, count: w * h * 4)
    let context = CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    var lum = [Double](repeating: 0, count: w * h)
    for i in 0..<(w * h) {
        lum[i] = (0.2126 * Double(pixels[i * 4]) + 0.7152 * Double(pixels[i * 4 + 1]) + 0.0722 * Double(pixels[i * 4 + 2])) / 255
    }
    // Rows top to bottom (the context's row 0 is the image's top), columns left to right; skip the outer 5% of the
    // other axis so a margin's corner does not count as texture.
    let rows = (0..<h).map { y in lum[(y * w + w / 20)..<(y * w + w - w / 20)] }
    let cols = (0..<w).map { x in ArraySlice((h / 20..<(h - h / 20)).map { lum[$0 * w + x] }) }
    let top = inset(rows), bottom = inset(rows.reversed())
    let left = inset(cols), right = inset(cols.reversed())
    // A little past the margin, so no line of it survives the scaling.
    let pad = 0.004
    return [Double(left) / Double(w) + pad, Double(top) / Double(h) + pad,
            Double(right) / Double(w) + pad, Double(bottom) / Double(h) + pad].map { $0 <= pad ? 0 : $0 }
}

func image(_ draw: (CGContext) -> Void) -> CGImage {
    let context = CGContext(data: nil, width: 550, height: 307, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    draw(context)
    return context.makeImage()!
}

/// Deterministic speckle: 2 px cells of random grey, the way fine engraving reads at this scale.
func texture(_ c: CGContext, _ rect: CGRect) {
    var seed: UInt32 = 12345
    for y in stride(from: rect.minY, to: rect.maxY, by: 2) {
        for x in stride(from: rect.minX, to: rect.maxX, by: 2) {
            seed = seed &* 1_664_525 &+ 1_013_904_223
            c.setFillColor(gray: CGFloat(seed >> 24) / 255, alpha: 1)
            c.fill(CGRect(x: x, y: y, width: 2, height: 2))
        }
    }
}

let args = Array(CommandLine.arguments.dropFirst())
if args.first == "--self-test" {
    // Noise texture everywhere, like engraving: no border.
    let bare = image { c in texture(c, CGRect(x: 0, y: 0, width: 550, height: 307)) }
    precondition(box(bare) == [0, 0, 0, 0], "no border: \(box(bare))")
    // A 20 px paper margin and a ruled line inside it, around the stripes.
    let framed = image { c in
        c.setFillColor(gray: 0.95, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: 550, height: 307))
        c.setStrokeColor(gray: 0.1, alpha: 1); c.setLineWidth(2); c.stroke(CGRect(x: 14, y: 14, width: 522, height: 279))
        texture(c, CGRect(x: 24, y: 24, width: 502, height: 259))
    }
    let found = box(framed)
    // 24 px of paper and rule: 24 / 550 of the width, 24 / 307 of the height, plus the 0.4% pad, within 1%.
    let expected = [24.0 / 550, 24.0 / 307, 24.0 / 550, 24.0 / 307].map { $0 + 0.004 }
    precondition(zip(found, expected).allSatisfy { abs($0 - $1) < 0.01 }, "framed: \(found)")
    print("self-test passed")
    exit(0)
}
guard let path = args.first, let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
      let picture = CGImageSourceCreateImageAtIndex(source, 0, nil) else { print("usage: border.swift <image>"); exit(1) }
print(box(picture).map { String(format: "%.4f", $0) }.joined(separator: " "))
