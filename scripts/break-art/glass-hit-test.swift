// Regression check for final review I1 (2026-10-09): the glass behind "No snoozes left" must not take the buttons'
// clicks. A standalone copy of BreakGlassBackground's structure (Sources/Island/Features/Breaks/BreakArtView.swift);
// keep the two in step. Run: swift scripts/break-art/glass-hit-test.swift  (every line must say fired ["<name>"]).
import AppKit
import SwiftUI

final class Flag { var taps: [String] = []; var frames: [String: CGRect] = [:] }
let space = "s"
let image = NSImage(size: NSSize(width: 160, height: 90), flipped: false) { r in NSColor.blue.setFill(); r.fill(); return true }
struct Glass<S: InsettableShape>: ViewModifier {
    let shape: S
    func body(content: Content) -> some View {
        content.background {
            ZStack {
                GeometryReader { proxy in
                    let f = proxy.frame(in: .named(space))
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                        .frame(width: 800, height: 600).offset(x: -f.minX, y: -f.minY)
                }
                shape.fill(.white.opacity(0.6))
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(.white.opacity(0.7), lineWidth: 1))
            .allowsHitTesting(false)
        }
    }
}
struct Pill: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.padding(.horizontal, 20).frame(height: 36)
            .modifier(Glass(shape: Capsule()))
            .background(Capsule().fill(.gray.opacity(0)))
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
    }
}
struct Screen: View {
    let flag: Flag
    let snoozesOpacity: Double
    var body: some View {
        GeometryReader { _ in
            VStack(spacing: 0) {
                Text("card").font(.system(size: 60)).padding(40).modifier(Glass(shape: RoundedRectangle(cornerRadius: 28)))
                VStack(spacing: 12) {
                    HStack(spacing: 10) {
                        Button("Skip") { flag.taps.append("Skip") }.buttonStyle(Pill()).background(GeometryReader { p in Color.clear.onAppear { flag.frames["Skip"] = p.frame(in: .named(space)) } })
                        Button("+1m") { flag.taps.append("+1m") }.buttonStyle(Pill()).background(GeometryReader { p in Color.clear.onAppear { flag.frames["+1m"] = p.frame(in: .named(space)) } })
                        Button("+5m") { flag.taps.append("+5m") }.buttonStyle(Pill()).background(GeometryReader { p in Color.clear.onAppear { flag.frames["+5m"] = p.frame(in: .named(space)) } })
                    }
                    Text("No snoozes left").padding(.horizontal, 12).padding(.vertical, 5)
                        .modifier(Glass(shape: Capsule()))
                        .opacity(snoozesOpacity)
                }
                .padding(.top, 40)
            }
            .frame(width: 800, height: 600)
        }
        .coordinateSpace(.named(space))
    }
}
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
func run(opacity: Double, clickName: String) -> String {
    let flag = Flag()
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.borderless], backing: .buffered, defer: false)
    window.alphaValue = 0.01
    let host = NSHostingView(rootView: Screen(flag: flag, snoozesOpacity: opacity))
    host.frame = NSRect(x: 0, y: 0, width: 800, height: 600)
    window.contentView = host
    window.orderFrontRegardless()
    RunLoop.main.run(until: Date().addingTimeInterval(0.5))
    let target: NSPoint? = flag.frames[clickName].map { NSPoint(x: $0.midX, y: 600 - $0.midY) }
    guard let p = target else { window.orderOut(nil); return "no frame for \(clickName)" }
    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        let e = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                   windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        window.sendEvent(e)
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
    }
    RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    window.orderOut(nil)
    return "snoozes opacity \(opacity), click \(clickName) at \(p): fired \(flag.taps)"
}
for opacity in [0.0, 1.0] { for name in ["Skip", "+1m", "+5m"] { print(run(opacity: opacity, clickName: name)) } }
