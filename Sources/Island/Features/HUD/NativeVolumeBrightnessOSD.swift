import AppKit
import CoreGraphics
import Foundation
import IslandCore
import ObjectiveC

/// macOS's own volume and brightness bezel, drawn bottom centre of a display by OSDUIHelper, through the private
/// OSD.framework loaded at runtime. Investigation of 2026-12-13 on macOS 27.2.1
/// (`~/Projects/_artifacts/island-trackpad-ref/osd/REPORT.md`): `+[OSDManager sharedManager]`, then
/// `showImage:onDisplayID:priority:msecUntilFade:filledChiclets:totalChiclets:locked:` (type encoding
/// `v48@0:8q16I24I28I32I36I40B44`). It is not the Dynamic Island banner, which needs a private entitlement.
/// Every piece is checked before use: a missing framework, class, selector or a changed signature makes `make()`
/// return nil, never a crash. Main thread only; the call is a one way message to OSDUIHelper.
@MainActor
final class NativeVolumeBrightnessOSD: VolumeBrightnessOSD {
    private typealias SharedManager = @convention(c) (AnyClass, Selector) -> Unmanaged<AnyObject>?
    private typealias ShowImage = @convention(c) (AnyObject, Selector, Int64, UInt32, UInt32, UInt32, UInt32, UInt32, Bool) -> Void

    private static let frameworkPath = "/System/Library/PrivateFrameworks/OSD.framework/OSD"
    private static let sharedName = "sharedManager"
    private static let showName = "showImage:onDisplayID:priority:msecUntilFade:filledChiclets:totalChiclets:locked:"
    /// The type encodings with their frame offsets taken out: `@16@0:8` and `v48@0:8q16I24I28I32I36I40B44`.
    private static let sharedTypes = "@@:"
    private static let showTypes = "v@:qIIIIIB"
    /// The priority and fade MonitorControl uses (report, presenter recommendations).
    private static let priority: UInt32 = 0x1f4
    private static let msecUntilFade: UInt32 = 1500

    private let manager: AnyObject
    private let selector: Selector
    private let showImage: ShowImage

    private init(manager: AnyObject, selector: Selector, showImage: @escaping ShowImage) {
        self.manager = manager
        self.selector = selector
        self.showImage = showImage
    }

    /// Loads OSD.framework and resolves the call once; nil when anything is missing or its signature changed.
    static func make() -> NativeVolumeBrightnessOSD? {
        guard dlopen(frameworkPath, RTLD_LAZY) != nil, let managerClass = NSClassFromString("OSDManager") else { return nil }
        let sharedSelector = NSSelectorFromString(sharedName)
        guard let sharedMethod = class_getClassMethod(managerClass, sharedSelector),
              types(of: sharedMethod) == sharedTypes else { return nil }
        let shared = unsafeBitCast(method_getImplementation(sharedMethod), to: SharedManager.self)
        guard let manager = shared(managerClass, sharedSelector)?.takeUnretainedValue(),
              let instanceClass = object_getClass(manager) else { return nil }
        let showSelector = NSSelectorFromString(showName)
        guard manager.responds(to: showSelector),
              let showMethod = class_getInstanceMethod(instanceClass, showSelector),
              types(of: showMethod) == showTypes else { return nil }
        let show = unsafeBitCast(method_getImplementation(showMethod), to: ShowImage.self)
        return NativeVolumeBrightnessOSD(manager: manager, selector: showSelector, showImage: show)
    }

    /// Volume shows on the display under the pointer, brightness on the display it changed. False when that display
    /// is not online, so the caller can fall back.
    func show(_ change: MediaKeyTap.Change) -> Bool {
        let bezel: NativeOSDBezel
        let display: CGDirectDisplayID
        switch change {
        case let .volume(level, muted):
            bezel = .volume(level: Double(level), muted: muted)
            display = Self.displayUnderPointer()
        case let .brightness(level, target):
            bezel = .brightness(level: Double(level))
            display = target
        }
        guard display != kCGNullDirectDisplay, CGDisplayIsOnline(display) != 0 else { return false }
        showImage(manager, selector, bezel.image.rawValue, display, Self.priority, Self.msecUntilFade,
                  bezel.filledChiclets, NativeOSDBezel.totalChiclets, false)
        return true
    }

    private static func types(of method: Method) -> String? {
        guard let encoding = method_getTypeEncoding(method) else { return nil }
        return String(cString: encoding).filter { !$0.isNumber }
    }

    private static func displayUnderPointer() -> CGDirectDisplayID {
        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) }
        return screen?.displayID ?? CGMainDisplayID()
    }
}
