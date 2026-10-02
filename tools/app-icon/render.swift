// Renders Island's app icon. From this folder:
//   swift render.swift && iconutil -c icns Island.iconset -o ../../Resources/Island.icns
import AppKit
import SwiftUI

struct WarmTile: View {
    var body: some View {
        ZStack {
            // Warm gradient: amber at the top left through coral to rose at the bottom right.
            LinearGradient(stops: [
                .init(color: Color(red: 1.00, green: 0.76, blue: 0.36), location: 0),
                .init(color: Color(red: 1.00, green: 0.50, blue: 0.34), location: 0.50),
                .init(color: Color(red: 0.90, green: 0.29, blue: 0.47), location: 1),
            ], startPoint: .topLeading, endPoint: .bottomTrailing)
            // A soft light from the top so the tile is not flat.
            RadialGradient(colors: [.white.opacity(0.28), .clear], center: UnitPoint(x: 0.3, y: 0.15), startRadius: 0, endRadius: 520)
            // The island.
            Capsule(style: .continuous)
                .fill(LinearGradient(colors: [Color(white: 0.13), Color(white: 0.02)], startPoint: .top, endPoint: .bottom))
                .overlay(Capsule(style: .continuous).stroke(LinearGradient(colors: [.white.opacity(0.35), .white.opacity(0.0)], startPoint: .top, endPoint: .center), lineWidth: 3))
                .overlay(Capsule(style: .continuous).fill(LinearGradient(colors: [.white.opacity(0.10), .clear], startPoint: .top, endPoint: .center)).padding(6))
                .frame(width: 520, height: 144)
                .shadow(color: Color(red: 0.45, green: 0.08, blue: 0.15).opacity(0.45), radius: 24, y: 16)
        }
        .frame(width: 824, height: 824)
        .clipShape(RoundedRectangle(cornerRadius: 185, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 185, style: .continuous).stroke(.white.opacity(0.12), lineWidth: 2))
        .shadow(color: .black.opacity(0.3), radius: 20, y: 14)
        .frame(width: 1024, height: 1024)
    }
}

@MainActor func save(_ name: String, size: CGFloat) {
    let r = ImageRenderer(content: WarmTile().scaleEffect(size / 1024).frame(width: size, height: size)); r.scale = 1
    if let img = r.nsImage, let t = img.tiffRepresentation, let rep = NSBitmapImageRep(data: t),
       let png = rep.representation(using: .png, properties: [:]) { try! png.write(to: URL(fileURLWithPath: name)) }
}
MainActor.assumeIsolated {
    let set = "Island.iconset"
    try? FileManager.default.createDirectory(atPath: set, withIntermediateDirectories: true)
    for base in [16, 32, 128, 256, 512] {
        save("\(set)/icon_\(base)x\(base).png", size: CGFloat(base))
        save("\(set)/icon_\(base)x\(base)@2x.png", size: CGFloat(base * 2))
    }
    save("icon-1024.png", size: 1024)
    print("ok")
}
