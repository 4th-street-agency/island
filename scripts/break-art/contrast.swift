// Measures the break screen's ink text on its light frosted glass over each image (glass A, Isaac 2026-10-09).
// The glass is the image blurred, under cream #FAF5E8 at 62%; the text is ink #17264D. The check takes the darkest
// spot of the blurred image behind the card and needs 4.5:1 there. (These constants mirror IslandCore's BreakArt.)
// Usage: swift scripts/break-art/contrast.swift [--self-test] <image>...
import CoreGraphics
import Foundation
import ImageIO

let tintOpacity = 0.62
let required = 4.5

func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
func luminance(_ r: Double, _ g: Double, _ b: Double) -> Double { 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b) }
let tint = luminance(0xFA / 255, 0xF5 / 255, 0xE8 / 255)
let ink = luminance(0x17 / 255, 0x26 / 255, 0x4D / 255)

/// The darkest spot behind the card: the image shrunk to 96 by 54 (about what the glass's blur leaves), then the
/// lowest luminance in the card's area (the middle 36% of the width, 28% of the height).
func darkestBehindCard(_ image: CGImage) -> Double {
    let w = 96, h = 54
    var pixels = [UInt8](repeating: 0, count: w * h * 4)
    let context = CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.interpolationQuality = .high
    context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    var darkest = 1.0
    for y in Int(Double(h) * 0.36)..<Int(Double(h) * 0.64) {
        for x in Int(Double(w) * 0.32)..<Int(Double(w) * 0.68) {
            let i = (y * w + x) * 4
            darkest = min(darkest, luminance(Double(pixels[i]) / 255, Double(pixels[i + 1]) / 255, Double(pixels[i + 2]) / 255))
        }
    }
    return darkest
}

func inkContrast(behind: Double) -> Double {
    ((1 - tintOpacity) * behind + tintOpacity * tint + 0.05) / (ink + 0.05)
}

func solid(_ value: UInt8) -> CGImage {
    var pixels = [UInt8](repeating: value, count: 64 * 36 * 4)
    for i in stride(from: 3, to: pixels.count, by: 4) { pixels[i] = 255 }
    let context = CGContext(data: &pixels, width: 64, height: 36, bitsPerComponent: 8, bytesPerRow: 64 * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    return context.makeImage()!
}

let args = Array(CommandLine.arguments.dropFirst())
if args.first == "--self-test" {
    let black = inkContrast(behind: darkestBehindCard(solid(0)))
    let white = inkContrast(behind: darkestBehindCard(solid(255)))
    precondition(black >= required, "ink must read on glass over black, got \(black)")
    precondition(white > black, "glass over white is lighter than over black")
    print("self-test passed")
    exit(0)
}
var failed = false
for path in args {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
        print("\(path)\tunreadable"); failed = true; continue
    }
    let ratio = inkContrast(behind: darkestBehindCard(image))
    if ratio < required { failed = true }
    let name = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
    print("\(name)\t\(String(format: "%.1f", ratio)):1\t\(ratio >= required ? "OK" : "TOO LOW")")
}
exit(failed ? 1 : 0)
