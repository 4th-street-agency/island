// Measures how much black scrim each image needs behind the break screen's centre content for white text at 4.5:1.
// Usage: swift scripts/break-art/contrast.swift [--self-test] <image>...
import CoreGraphics
import Foundation
import ImageIO

let floorScrim = 0.45, capScrim = 0.75
/// White text at 4.5:1 needs the background's relative luminance at or under (1.05 / 4.5) - 0.05.
let maxLuminance = 1.05 / 4.5 - 0.05

func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }

/// The 95th percentile luminance of the centre region (the middle 50% of the width, 40% of the height), read from
/// a 480 by 270 copy of the image.
func centreLuminance(_ image: CGImage) -> Double {
    let w = 480, h = 270
    var pixels = [UInt8](repeating: 0, count: w * h * 4)
    let context = CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.interpolationQuality = .high
    context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    var values: [Double] = []
    for y in Int(Double(h) * 0.3)..<Int(Double(h) * 0.7) {
        for x in Int(Double(w) * 0.25)..<Int(Double(w) * 0.75) {
            let i = (y * w + x) * 4
            let r = linear(Double(pixels[i]) / 255), g = linear(Double(pixels[i + 1]) / 255), b = linear(Double(pixels[i + 2]) / 255)
            values.append(0.2126 * r + 0.7152 * g + 0.0722 * b)
        }
    }
    values.sort()
    return values[Int(Double(values.count - 1) * 0.95)]
}

/// The scrim needed, floored at 45%; over 75% means the image is too bright to use.
func neededScrim(_ luminance: Double) -> Double {
    guard luminance > maxLuminance else { return floorScrim }
    return max(floorScrim, 1 - maxLuminance / luminance)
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
    precondition(neededScrim(centreLuminance(solid(0))) == floorScrim, "black needs only the floor")
    precondition(neededScrim(centreLuminance(solid(255))) > capScrim, "white is too bright")
    let cream = neededScrim(centreLuminance(solid(235)))
    precondition(cream > 0.7 && cream < 0.8, "cream needs about 77%, got \(cream)")
    print("self-test passed")
    exit(0)
}
var failed = false
for path in args {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
        print("\(path)\tunreadable"); failed = true; continue
    }
    let needed = neededScrim(centreLuminance(image))
    let ok = needed <= capScrim
    if !ok { failed = true }
    let name = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
    print("\(name)\t\(String(format: "%.2f", needed))\t\(ok ? "OK" : "TOO BRIGHT")")
}
exit(failed ? 1 : 0)
