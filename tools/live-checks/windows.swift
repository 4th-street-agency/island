import AppKit
let m = NSEvent.mouseLocation, h = NSScreen.screens[0].frame.height
print("mouse \(Int(m.x)),\(Int(h - m.y)) front \(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "-")")
let l = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]]
for w in l where (w[kCGWindowOwnerName as String] as? String) == "Island" {
  let b = w[kCGWindowBounds as String] as! [String: Double]
  print("  layer \(w[kCGWindowLayer as String]!) share \(w[kCGWindowSharingState as String]!) \(Int(b["X"]!)),\(Int(b["Y"]!)) \(Int(b["Width"]!))x\(Int(b["Height"]!))")
}
