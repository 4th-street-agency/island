import Foundation

/// macOS's own accessory animations: the looping banners BluetoothUIService shows when AirPods or Beats connect,
/// `Banner-PID-<decimal product ID>-mov/Banner-PID-<pid>[-<variant>]-Loop.mov`, 168 x 168 HEVC with alpha at 60 fps.
/// Island reads them at runtime from the Mac it runs on, so they match the system exactly; they are never copied
/// into the repo, the app bundle or the disk image (scripts/check-shared-assets.sh fails the build if one is).
public enum SystemBanner {
    public static let resources = "/System/Library/CoreServices/BluetoothUIService.app/Contents/Resources"

    /// The products macOS 27 has a banner for, named from one frame of each. Only for reading and tests: at runtime
    /// any banner folder present for the device's product ID counts, so a newer macOS needs no change here.
    public static let products: [Int: String] = [
        0x2002: "AirPods", 0x200F: "AirPods (2nd generation)", 0x2013: "AirPods (3rd generation)", 0x2019: "AirPods 4",
        0x200E: "AirPods Pro", 0x2014: "AirPods Pro 2", 0x2027: "AirPods Pro 3",
        0x200A: "AirPods Max", 0x201F: "AirPods Max (USB-C)",
        0x2006: "Beats Solo3", 0x2009: "Beats Studio3", 0x200B: "Powerbeats Pro", 0x200C: "Beats Solo Pro",
        0x2011: "Beats Studio Buds", 0x2012: "Beats Fit Pro", 0x2016: "Beats Studio Buds +", 0x2017: "Beats Studio Pro",
        0x201D: "Powerbeats Pro 2", 0x2025: "Beats Solo 4", 0x2026: "Beats Solo Buds", 0x202F: "Powerbeats Fit",
        // An on-ear Beats headphone with no name of its own in what macOS shows.
        0x2038: "Beats headphones",
    ]

    /// Products with no banner of their own that look exactly like one that has one (a new connector or chip).
    static let lookAlikes: [Int: Int] = [
        0x2024: 0x2014,  // AirPods Pro 2 with USB-C
        0x201B: 0x2019,  // AirPods 4 with active noise cancellation
    ]

    /// AirPods Max colours (`AccessoryVideo.maxColors`) by banner variant, `Banner-PID-<pid>-<n>-Loop.mov`, read off
    /// one frame of each variant. Island's "red" is the Lightning model's pink.
    static let maxVariants: [Int: [String: Int]] = [
        0x200A: ["space-gray": 15, "silver": 16, "green": 17, "red": 2, "sky-blue": 3],
        0x201F: ["midnight": 18, "starlight": 19, "blue": 20, "orange": 21, "purple": 22],
    ]

    /// "0x2027" (system_profiler's device_productID) as the banners' decimal number, 8231.
    public static func productNumber(_ productID: String?) -> Int? {
        guard let id = productID?.lowercased(), id.hasPrefix("0x") else { return nil }
        return Int(id.dropFirst(2), radix: 16)
    }

    /// The loop to play for a device, as a path inside `resources`, or nil when this Mac has none for it.
    /// `contents` lists a folder inside `resources` (nil when it does not exist). In order: on AirPods Max the
    /// chosen colour (from the other generation when only it came in that colour), then the device's own
    /// `-Loop.mov`, its `-default-Loop.mov`, then its lowest numbered colour; a look-alike's banner after its own.
    public static func loop(productID: String?, maxColor: String?, contents: (String) -> [String]?) -> String? {
        guard let pid = productNumber(productID) else { return nil }
        if let maxColor, maxVariants[pid] != nil {
            for maxPID in [pid] + maxVariants.keys.sorted().filter({ $0 != pid }) {
                guard let variant = maxVariants[maxPID]?[maxColor] else { continue }
                let file = "Banner-PID-\(maxPID)-\(variant)-Loop.mov"
                if contents(folder(maxPID))?.contains(file) == true { return "\(folder(maxPID))/\(file)" }
            }
        }
        for candidate in [pid] + (lookAlikes[pid].map { [$0] } ?? []) {
            guard let files = contents(folder(candidate)) else { continue }
            let prefix = "Banner-PID-\(candidate)-"
            for file in ["\(prefix)Loop.mov", "\(prefix)default-Loop.mov"] where files.contains(file) {
                return "\(folder(candidate))/\(file)"
            }
            let numbered = files.compactMap { file -> (Int, String)? in
                guard file.hasPrefix(prefix), file.hasSuffix("-Loop.mov") else { return nil }
                return Int(file.dropFirst(prefix.count).dropLast("-Loop.mov".count)).map { ($0, file) }
            }
            if let lowest = numbered.min(by: { $0.0 < $1.0 }) { return "\(folder(candidate))/\(lowest.1)" }
        }
        return nil
    }

    static func folder(_ pid: Int) -> String { "Banner-PID-\(pid)-mov" }
}

/// Where a connected accessory's spin comes from.
public enum AccessoryVideoSource: Equatable, Sendable {
    /// One of macOS's banner loops, as an absolute path on this Mac.
    case systemBanner(String)
    /// One of Island's own renders in the app bundle, by name.
    case render(String)
}

extension AccessoryVideo {
    /// Every source to try, best first: macOS's own banner for the device, then Island's renders for its model
    /// (`candidates`). Empty for devices with neither (other brands; Beats on a Mac without their banner).
    public static func sources(productID: String?, name: String, maxColor: String,
                               bannerContents: (String) -> [String]?) -> [AccessoryVideoSource] {
        var sources: [AccessoryVideoSource] = []
        if let loop = SystemBanner.loop(productID: productID, maxColor: maxColor, contents: bannerContents) {
            sources.append(.systemBanner("\(SystemBanner.resources)/\(loop)"))
        }
        if let render = self.name(productID: productID, name: name, maxColor: maxColor) {
            sources += candidates(for: render).map(AccessoryVideoSource.render)
        }
        return sources
    }
}
