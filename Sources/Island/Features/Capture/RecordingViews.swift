import AppKit
import AVFoundation
import SwiftUI
import IslandCore

/// The island while recording, under the pointer (2026-10-26): the time, and Mic, Camera, Discard and a big Stop.
struct RecordingControlsView: View {
    @ObservedObject var recording: RecordingFlow
    @State private var pulse = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Circle().fill(Color(hex: RecordingFlow.tintHex) ?? .red).frame(width: 10, height: 10)
                    .opacity(pulse ? 0.35 : 1)
                    .animation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true), value: pulse)
                    .onAppear { pulse = true }
                Text("Recording").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                Spacer()
                Text(RecordingText.elapsed(recording.elapsed))
                    .font(.system(size: 20, weight: .semibold).monospacedDigit()).foregroundStyle(.white)
            }
            HStack(spacing: 8) {
                ControlButton(symbol: recording.useMicrophone ? "mic.fill" : "mic.slash.fill",
                              help: recording.useMicrophone ? "Turn the microphone off" : "Turn the microphone on",
                              dimmed: !recording.useMicrophone, action: recording.toggleMicrophone)
                ControlButton(symbol: recording.cameraOn ? "video.fill" : "video.slash.fill",
                              help: recording.cameraOn ? "Hide the camera" : "Show the camera",
                              dimmed: !recording.cameraOn, action: recording.toggleCamera)
                ControlButton(symbol: "trash", help: "Discard the recording", dimmed: false, action: recording.discard)
                Spacer()
                Button(action: recording.stop) {
                    HStack(spacing: 6) {
                        Image(systemName: "stop.fill").font(.system(size: 11, weight: .bold))
                        Text("Stop").font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .frame(height: 34)
                    .background(Capsule().fill(Color(hex: RecordingFlow.tintHex) ?? .red))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Stop and keep the recording (⌥⇧7)")
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

private struct ControlButton: View {
    let symbol: String
    let help: String
    let dimmed: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(dimmed ? 0.5 : 1))
                .frame(width: 34, height: 34)
                .background(Circle().fill(Color.white.opacity(0.14)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

/// A finished recording playing in the card, muted and looping (2026-10-26: "preview the video like a screenshot").
struct LoopingVideoView: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> PlayerView { PlayerView(url: url) }
    func updateNSView(_ view: PlayerView, context: Context) { view.play(url) }

    final class PlayerView: NSView {
        private let player = AVQueuePlayer()
        private var looper: AVPlayerLooper?
        private var current: URL?

        init(url: URL) {
            super.init(frame: .zero)
            wantsLayer = true
            let layer = AVPlayerLayer(player: player)
            layer.videoGravity = .resizeAspect
            self.layer = layer
            player.isMuted = true
            play(url)
        }

        required init?(coder: NSCoder) { nil }

        func play(_ url: URL) {
            guard url != current else { return }
            current = url
            looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
            player.play()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil { player.pause() } else { player.play() }
        }
    }
}
