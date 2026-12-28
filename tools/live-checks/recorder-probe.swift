import AppKit
import AVFoundation
import ScreenCaptureKit
setvbuf(stdout, nil, _IONBF, 0)
guard CGPreflightScreenCaptureAccess() else { print("NO_SCREEN_ACCESS"); exit(2) }
print("mic auth \(AVCaptureDevice.authorizationStatus(for: .audio).rawValue)")
func idle() -> Double { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) }
final class D: NSObject, SCRecordingOutputDelegate, SCStreamDelegate, @unchecked Sendable {
  let n: String; let t0 = Date(); init(_ n: String) { self.n = n }
  func say(_ s: String) { print(String(format: "%@ %.2f %@", n, Date().timeIntervalSince(t0), s)) }
  func recordingOutputDidStartRecording(_ r: SCRecordingOutput) { say("started") }
  func recordingOutputDidFinishRecording(_ r: SCRecordingOutput) { say("FINISHED duration \(r.recordedDuration.seconds)") }
  func recordingOutput(_ r: SCRecordingOutput, didFailWithError e: Error) { say("FAILED \(e)") }
  func stream(_ s: SCStream, didStopWithError e: Error) { say("STREAM STOPPED \(e)") }
}
let app = NSApplication.shared; app.setActivationPolicy(.prohibited)
let w = NSPanel(contentRect: NSRect(x: 60, y: 60, width: 60, height: 60), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
w.level = .floating; w.ignoresMouseEvents = true; w.backgroundColor = .red
var k = 0
@MainActor func one(_ n: String, _ content: SCShareableContent, audio: Bool, _ change: @escaping (SCStream, SCStreamConfiguration, SCDisplay) async throws -> Void) async {
  let d = D(n), disp = content.displays[0]
  let c = SCStreamConfiguration(); c.sourceRect = CGRect(x: 40, y: disp.height - 140, width: 100, height: 100); c.width = 200; c.height = 200
  c.minimumFrameInterval = CMTime(value: 1, timescale: 30); c.showsCursor = true; c.queueDepth = 6; c.capturesAudio = audio; c.excludesCurrentProcessAudio = true
  let rc = SCRecordingOutputConfiguration(); rc.outputURL = URL(fileURLWithPath: "\(n).mp4"); rc.outputFileType = .mp4; rc.videoCodecType = .h264
  try? FileManager.default.removeItem(at: rc.outputURL)
  let out = SCRecordingOutput(configuration: rc, delegate: d)
  let s = SCStream(filter: SCContentFilter(display: disp, excludingWindows: []), configuration: c, delegate: d)
  do {
    try s.addRecordingOutput(out); try await s.startCapture()
    try await Task.sleep(for: .seconds(2)); d.say("before change \(out.recordedDuration.seconds)")
    try await change(s, c, disp); d.say("changed")
    try await Task.sleep(for: .seconds(4)); d.say("before stop \(out.recordedDuration.seconds)")
    try await s.stopCapture(); try await Task.sleep(for: .seconds(1))
  } catch { d.say("ERROR \(error)") }
}
Task { @MainActor in
  for _ in 0..<300 where idle() < 15 { try? await Task.sleep(for: .seconds(4)) }
  guard idle() >= 15 else { print("NEVER_IDLE"); exit(3) }
  w.orderFrontRegardless()
  Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { _ in MainActor.assumeIsolated { k += 1; w.backgroundColor = NSColor(hue: CGFloat(k % 20) / 20, saturation: 1, brightness: 1, alpha: 1) } }
  let content = try! await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
  async let a: Void = one("A-none", content, audio: false) { _, _, _ in }
  async let b: Void = one("B-cursor", content, audio: false) { s, c, _ in c.showsCursor = false; try await s.updateConfiguration(c) }
  async let c: Void = one("C-same", content, audio: false) { s, c, _ in try await s.updateConfiguration(c) }
  async let e: Void = one("D-cursor-audio", content, audio: true) { s, c, _ in c.showsCursor = false; try await s.updateConfiguration(c) }
  async let f: Void = one("E-audio-off", content, audio: true) { s, c, _ in c.capturesAudio = false; try await s.updateConfiguration(c) }
  async let g: Void = one("F-filter", content, audio: false) { s, _, d in try await s.updateContentFilter(SCContentFilter(display: d, excludingWindows: [])) }
  _ = await (a, b, c, e, f, g); exit(0)
}
app.run()
