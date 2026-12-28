// Checks the Mic button fix's switch on its own (2026-12-28): one stream with system sound, two output swaps 2 s apart
// around a configuration change, as `ScreenRecorder.setMicrophone` does. Records no microphone. Usage:
//   swiftc -O segment-probe.swift -o /tmp/segment-probe && /tmp/segment-probe "$(mktemp -d)"
// Expected: part1, part2 and part3 each about 2 s, none FAILED, no STREAM STOPPED.
import AppKit
import AVFoundation
import ScreenCaptureKit
setvbuf(stdout, nil, _IONBF, 0)
guard CGPreflightScreenCaptureAccess() else { print("NO_SCREEN_ACCESS"); exit(2) }
func idle() -> Double { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) }
let t0 = Date()
func say(_ s: String) { print(String(format: "%.2f %@", Date().timeIntervalSince(t0), s)) }
final class D: NSObject, SCRecordingOutputDelegate, SCStreamDelegate, @unchecked Sendable {
  let n: String; init(_ n: String) { self.n = n }
  func recordingOutputDidStartRecording(_ r: SCRecordingOutput) { say("\(n) started") }
  func recordingOutputDidFinishRecording(_ r: SCRecordingOutput) { say("\(n) FINISHED \(r.recordedDuration.seconds)") }
  func recordingOutput(_ r: SCRecordingOutput, didFailWithError e: Error) { say("\(n) FAILED \(e)") }
  func stream(_ s: SCStream, didStopWithError e: Error) { say("STREAM STOPPED \(e)") }
}
let app = NSApplication.shared; app.setActivationPolicy(.prohibited)
let w = NSPanel(contentRect: NSRect(x: 60, y: 60, width: 60, height: 60), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
w.level = .floating; w.ignoresMouseEvents = true; w.backgroundColor = .red
var k = 0
let dir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
var delegates: [D] = []
@MainActor func output(_ i: Int) -> SCRecordingOutput {
  let rc = SCRecordingOutputConfiguration(); rc.outputURL = dir.appendingPathComponent("part\(i).mp4"); rc.outputFileType = .mp4; rc.videoCodecType = .h264
  try? FileManager.default.removeItem(at: rc.outputURL)
  let d = D("part\(i)"); delegates.append(d)
  return SCRecordingOutput(configuration: rc, delegate: d)
}
func probe(_ url: URL) async -> String {
  let a = AVURLAsset(url: url)
  let d = (try? await a.load(.duration))?.seconds ?? -1
  let v = (try? await a.loadTracks(withMediaType: .video)) ?? []
  let s = (try? await a.loadTracks(withMediaType: .audio)) ?? []
  var parts = ["\(url.lastPathComponent) \(String(format: "%.2f", d)) s, video \(v.count), audio \(s.count)"]
  for t in s { if let r = try? await t.load(.timeRange) { parts.append(String(format: "audio %.2f+%.2f", r.start.seconds, r.duration.seconds)) } }
  for t in v { if let r = try? await t.load(.timeRange) { parts.append(String(format: "video %.2f+%.2f", r.start.seconds, r.duration.seconds)) } }
  return parts.joined(separator: "; ")
}
Task { @MainActor in
  for _ in 0..<300 where idle() < 15 { try? await Task.sleep(for: .seconds(4)) }
  guard idle() >= 15 else { print("NEVER_IDLE"); exit(3) }
  w.orderFrontRegardless()
  Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { _ in MainActor.assumeIsolated { k += 1; w.backgroundColor = NSColor(hue: CGFloat(k % 20) / 20, saturation: 1, brightness: 1, alpha: 1) } }
  let content = try! await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
  let disp = content.displays[0]
  let c = SCStreamConfiguration(); c.sourceRect = CGRect(x: 40, y: disp.height - 140, width: 100, height: 100); c.width = 200; c.height = 200
  c.minimumFrameInterval = CMTime(value: 1, timescale: 30); c.showsCursor = true; c.queueDepth = 6; c.capturesAudio = true; c.excludesCurrentProcessAudio = true
  let sd = D("stream"); delegates.append(sd)
  let s = SCStream(filter: SCContentFilter(display: disp, excludingWindows: []), configuration: c, delegate: sd)
  do {
    var out = output(1)
    try s.addRecordingOutput(out); try await s.startCapture(); say("capture started")
    for i in 2...3 {
      try await Task.sleep(for: .seconds(2))
      say("switch \(i) begins, part \(i-1) at \(out.recordedDuration.seconds)")
      try s.removeRecordingOutput(out); say("removed")
      c.capturesAudio.toggle(); try await s.updateConfiguration(c); say("config updated audio=\(c.capturesAudio)")
      out = output(i); try s.addRecordingOutput(out); say("added part\(i)")
    }
    try await Task.sleep(for: .seconds(2))
    say("stopping, last part at \(out.recordedDuration.seconds)")
    try await s.stopCapture(); say("stopped")
    try await Task.sleep(for: .seconds(1.5))
  } catch { say("ERROR \(error)") }
  for i in 1...3 { print(await probe(dir.appendingPathComponent("part\(i).mp4"))) }
  exit(0)
}
app.run()
