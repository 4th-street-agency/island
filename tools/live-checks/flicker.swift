import AppKit
let a = CommandLine.arguments.compactMap(Double.init), h = NSScreen.screens[0].frame.height
let app = NSApplication.shared; app.setActivationPolicy(.prohibited)
let w = NSPanel(contentRect: NSRect(x: a[0], y: h - a[1] - 30, width: 30, height: 30), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
w.level = .floating; w.ignoresMouseEvents = true; w.orderFrontRegardless()
var k = 0
Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { _ in MainActor.assumeIsolated { k += 1; w.backgroundColor = NSColor(hue: CGFloat(k % 20) / 20, saturation: 1, brightness: 1, alpha: 1) } }
DispatchQueue.main.asyncAfter(deadline: .now() + a[2]) { exit(0) }
app.run()
