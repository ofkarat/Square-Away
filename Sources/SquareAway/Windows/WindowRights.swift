// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit
import ApplicationServices

/// The permission of macOS to do anything with any program. Square Away manages without it: windows are moved by Apple's own
/// app Shortcuts. With it they jump at once, and minimized ones come along too. Only a window in full screen cannot do without:
/// nobody else brings it back.
///
/// Up to macOS 27.2 it is a switch in System Settings. Since 27.3 it may also be given for single programs, and that is enough
/// for their windows in full screen.
enum WindowRights {
    /// The names of the new options are looked up, so that the app also runs where they do not exist.
    private static func constant(_ name: String) -> CFString? {
        guard let place = dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) else { return nil }
        return place.assumingMemoryBound(to: CFString?.self).pointee
    }

    private static let target = constant("kAXTrustedCheckOptionTargetBundleIdentifier")
    private static let all = constant("kAXTrustedCheckTargetAllApplications") ?? "" as CFString
    private static let prompt = "AXTrustedCheckOptionPrompt" as CFString
    /// The permission is given for single programs or for everything. For everything macOS asks about every danger by itself and
    /// puts the switch behind a plus.
    static var isDivided: Bool { target != nil }

    /// The answer may change at any moment, so nobody keeps it.
    static var isFull: Bool {
        guard let target else { return AXIsProcessTrusted() }
        return AXIsProcessTrustedWithOptions([target: all] as CFDictionary)
    }

    /// Whether the windows of a program may be reached directly.
    static func reaches(_ id: String) -> Bool { isFull || target.map { AXIsProcessTrustedWithOptions([$0: id as CFString] as CFDictionary) } == true }

    /// Lets macOS ask the user about these programs, all in one go.
    static func ask(about ids: [String]) {
        guard let target, let first = ids.first else { return }
        let options: [CFString: Any] = [target: ids.count == 1 ? first as Any : ids, prompt: true]
        _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    /// Puts Square Away on the list of those that have asked, and opens the list.
    static func request() {
        var options: [CFString: Any] = [prompt: true]
        if let target { options[target] = all }
        _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") { NSWorkspace.shared.open(url) }
    }
}
