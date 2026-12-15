// SPDX-License-Identifier: GPL-3.0-or-later
// The brightness slider's value for a display, read only.
//
// DisplayServices is private. The public ways do not give the value on Apple silicon: IODisplayGetFloatParameter needs an
// IODisplayConnect service, which is not there, and the IORegistry's AppleARMBacklight "brightness" stood at 50% while
// the screen was at 0 (a Mac17,3 on macOS 27.2.1, 15 Dec 2026: DisplayServices said 0, and so did the panel's light).
// Checked on that version only. Without the framework or the function, or when a display refuses, the answer is nil and
// the brightness is not announced; nothing else changes.
import CoreGraphics
import Foundation

nonisolated enum DisplayBrightness {
    private typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private static let get: Get? = {
        guard let framework = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY),
              let symbol = dlsym(framework, "DisplayServicesGetBrightness") else {
            Log.info("brightness: DisplayServices is not available; the brightness keys are not announced")
            return nil
        }
        return unsafeBitCast(symbol, to: Get.self)
    }()

    /// 0 to 100: the display under the pointer if it has a brightness, then the Mac's own, then any other.
    static func percent() -> Int? {
        guard let get else { return nil }
        for display in displays() {
            var value: Float = -1
            if get(display, &value) == 0, let percent = SystemLevelKeys.percent(value) { return percent }
        }
        return nil
    }

    private static func displays() -> [CGDirectDisplayID] {
        var found = [CGDirectDisplayID](repeating: 0, count: 16), count: UInt32 = 0
        var ordered: [CGDirectDisplayID] = []
        if let pointer = CGEvent(source: nil)?.location,
           CGGetDisplaysWithPoint(pointer, UInt32(found.count), &found, &count) == .success {
            ordered += found.prefix(Int(count))
        }
        if CGGetOnlineDisplayList(UInt32(found.count), &found, &count) == .success {
            let online = found.prefix(Int(count))
            ordered += online.filter { CGDisplayIsBuiltin($0) != 0 } + online.filter { CGDisplayIsBuiltin($0) == 0 }
        }
        return ordered
    }
}
