import Foundation

public enum ClockText {
    /// 65 -> "1:05", 3725 -> "1:02:05".
    public static func format(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, secs)
                         : String(format: "%d:%02d", minutes, secs)
    }

    /// The widest string `format` can produce for any time up to `duration` (digits at their widest), for
    /// sizing a label once: 214 -> "8:88", 600 -> "88:88", 3725 -> "8:88:88". Unknown length reads "Live".
    public static func widestSample(for duration: TimeInterval) -> String {
        if duration >= 36_000 { return "88:88:88" }
        if duration >= 3600 { return "8:88:88" }
        if duration >= 600 { return "88:88" }
        return "8:88"
    }
}

public enum TintMath {
    public static func hsb(red r: Double, green g: Double, blue b: Double) -> (hue: Double, saturation: Double, brightness: Double) {
        let maxValue = max(r, g, b)
        let minValue = min(r, g, b)
        let delta = maxValue - minValue
        var hue = 0.0
        if delta > 0 {
            if maxValue == r { hue = ((g - b) / delta).truncatingRemainder(dividingBy: 6) }
            else if maxValue == g { hue = (b - r) / delta + 2 }
            else { hue = (r - g) / delta + 4 }
            hue /= 6
            if hue < 0 { hue += 1 }
        }
        return (hue, maxValue == 0 ? 0 : delta / maxValue, maxValue)
    }

    /// Keeps the artwork's hue but makes sure it reads on black.
    public static func legibleTint(red: Double, green: Double, blue: Double) -> (hue: Double, saturation: Double, brightness: Double) {
        let color = hsb(red: red, green: green, blue: blue)
        return (color.hue, min(0.9, color.saturation * 1.2), max(0.75, color.brightness))
    }
}

/// A calm, organic bar pattern for the playback waveform. Not real audio: that would need audio capture.
public enum WaveformLevels {
    public static func level(bar: Int, time: Double) -> Double {
        let b = Double(bar)
        let fast = sin(time * (5.3 + b * 1.7) + b * 1.3)
        let slow = sin(time * 2.1 + b * 0.9)
        return 0.3 + 0.7 * min(1, abs(fast * 0.7 + slow * 0.3))
    }
}
