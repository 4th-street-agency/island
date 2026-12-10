import AppKit
import CoreImage
import SwiftUI
import IslandCore

/// Loads the bundled landscapes and the blurred copy the glass shows, keeping only the one in use. A photo (Your
/// photos) is stored here by `PhotoArtProvider` under its "photo:" key and lives only in memory, in the same single
/// entry: storing one lets go of the landscape or photo before it.
@MainActor
enum BreakArtLibrary {
    private static var cached: (slug: String, image: NSImage, blurred: NSImage?)?

    /// Keeps a photo (and its blurred copy, if made already) as the one entry.
    static func store(_ image: NSImage, key: String, blurred: NSImage? = nil) {
        cached = (key, image, blurred)
    }

    static func image(_ slug: String) -> NSImage? {
        load(slug)?.image
    }

    /// The image shrunk to 960 px wide and blurred: what the glass card, the clock pill and the buttons show through.
    static func blurred(_ slug: String) -> NSImage? {
        guard let entry = load(slug) else { return nil }
        if let blurred = entry.blurred { return blurred }
        let blurred = entry.image.cgImage(forProposedRect: nil, context: nil, hints: nil)
            .flatMap(makeBlurred)
            .map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
        cached = (slug, entry.image, blurred)
        return blurred
    }

    private static func load(_ slug: String) -> (image: NSImage, blurred: NSImage?)? {
        if let cached, cached.slug == slug { return (cached.image, cached.blurred) }
        // A photo is only ever what was stored: one that is not the entry any more is gone, not in the bundle.
        if PhotoArt.localIdentifier(fromKey: slug) != nil { return nil }
        guard let url = Bundle.main.url(forResource: slug, withExtension: BreakArt.fileExtension,
                                        subdirectory: BreakArt.folder),
              let image = NSImage(contentsOf: url), image.isValid else { return nil }
        cached = (slug, image, nil)
        return (image, nil)
    }

    /// Off the main actor too: `PhotoArtProvider` blurs a photo while it loads it.
    nonisolated static func makeBlurred(_ image: CGImage) -> CGImage? {
        let source = CIImage(cgImage: image)
        let scale = 960 / source.extent.width
        let small = source.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let blurred = small.clampedToExtent().applyingGaussianBlur(sigma: 16).cropped(to: small.extent)
        return CIContext().createCGImage(blurred, from: small.extent)
    }
}

/// Which landscape the next break shows, from the saved rotation (`breaks.art.queue`).
@MainActor
final class BreakArtPicker {
    static let shared = BreakArtPicker()

    /// Set by the debug route: the next break shows this one, once.
    var forced: String?
    private var rotation = BreakArtRotation(stored: Prefs.string(.breaksArtQueue))

    func next() -> String? {
        if let forced {
            self.forced = nil
            return forced
        }
        var generator = SystemRandomNumberGenerator()
        let slug = rotation.next(using: &generator)
        save()
        return slug
    }

    /// For the Settings preview: the next break's image, not taken.
    func peek() -> String? {
        var generator = SystemRandomNumberGenerator()
        let slug = rotation.peek(using: &generator)
        save()
        return slug
    }

    /// Writes only a change: the Settings preview peeks every second, and every write wakes each feature's sync.
    private func save() {
        let stored = rotation.stored
        if Prefs.string(.breaksArtQueue) != stored { Prefs.set(stored, .breaksArtQueue) }
    }
}

/// What the break screen's glass shows: the blurred landscape and the size of the screen it fills. Set in the
/// environment by `BreakArtStage`; nil on the dimmed desktop, where everything draws white as before.
struct BreakGlassSource {
    static let space = "breakScreen"
    let blurred: NSImage
    let screen: CGSize
}

extension EnvironmentValues {
    @Entry var breakGlass: BreakGlassSource? = nil
}

enum BreakInk {
    /// White on the dimmed desktop; deep ink blue on glass (glass A, Isaac 2026-10-09).
    static func color(_ glass: BreakGlassSource?) -> Color {
        glass == nil ? .white : (Color(hex: BreakArt.inkHex) ?? .black)
    }
}

/// Light frosted glass behind a view on the landscapes: the blurred image lined up with the screen, cream over it,
/// a thin white edge. Nothing on the dimmed desktop.
struct BreakGlassBackground<S: InsettableShape>: ViewModifier {
    let shape: S
    @Environment(\.breakGlass) private var glass

    func body(content: Content) -> some View {
        content.background {
            if let glass {
                ZStack {
                    GeometryReader { proxy in
                        let frame = proxy.frame(in: .named(BreakGlassSource.space))
                        Image(nsImage: glass.blurred)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: glass.screen.width, height: glass.screen.height)
                            .offset(x: -frame.minX, y: -frame.minY)
                    }
                    shape.fill((Color(hex: BreakArt.glassTintHex) ?? .white).opacity(BreakArt.glassTintOpacity))
                }
                .clipShape(shape)
                .overlay(shape.strokeBorder(.white.opacity(0.7), lineWidth: 1))
                // Decoration only: the screen-sized image under the clip would otherwise take clicks meant for
                // the buttons (final review I1: "No snoozes left" swallowed Skip, +1m and +5m).
                .allowsHitTesting(false)
            }
        }
    }
}

extension View {
    func breakGlass<S: InsettableShape>(_ shape: S) -> some View {
        modifier(BreakGlassBackground(shape: shape))
    }
}

/// The landscape behind a break screen (or its Settings preview) and the glass source its content draws on.
/// With no slug, or an image that will not load, it draws only `content`: the dimmed desktop look.
struct BreakArtStage<Content: View>: View {
    let slug: String?
    /// When the break started and how long it lasts: a new break restarts the drift.
    let startedAt: Date
    let duration: TimeInterval
    @ViewBuilder var content: Content

    var body: some View {
        GeometryReader { proxy in
            let image = slug.flatMap { BreakArtLibrary.image($0) }
            let glass = slug.flatMap { BreakArtLibrary.blurred($0) }.map { BreakGlassSource(blurred: $0, screen: proxy.size) }
            ZStack {
                if let image {
                    BreakArtView(image: image, duration: duration)
                        .id(startedAt)
                }
                content
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .environment(\.breakGlass, image == nil ? nil : glass)
        }
        .coordinateSpace(.named(BreakGlassSource.space))
    }
}

/// A landscape filling the screen at full brightness, drifting slowly larger over the break.
struct BreakArtView: View {
    let image: NSImage
    /// The break's length: the drift runs over all of it.
    let duration: TimeInterval
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(PrefKey.breaksArtZoom.rawValue) private var zoom = true
    @State private var drifted = false

    var body: some View {
        GeometryReader { proxy in
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fill)
                .frame(width: proxy.size.width, height: proxy.size.height)
                .scaleEffect(BreakArt.driftScale(progress: drifted ? 1 : 0, reduceMotion: reduceMotion, zoom: zoom))
                .clipped()
        }
        .onAppear {
            withAnimation(.linear(duration: max(1, duration))) { drifted = true }
        }
    }
}
