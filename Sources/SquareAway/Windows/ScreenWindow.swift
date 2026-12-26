// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit

/// A window as macOS shows it to everybody: whose it is and where it stands, but neither its name nor what is in it.
/// Places are counted from the upper left corner of the main display, y points down. This needs no permission.
struct ScreenWindow: Equatable, Sendable {
    /// The number macOS gives to every window.
    let id: CGWindowID
    let pid: pid_t
    let frame: CGRect

    /// The windows on the desktop in front, from the front to the back.
    static func all() -> [ScreenWindow] { front().filter { $0.frame.width >= 150 && $0.frame.height >= 100 } }

    /// The same with the smallest ones: strips, palettes.
    static func front() -> [ScreenWindow] { list(.optionOnScreenOnly) }

    /// The windows of all desktops, the smallest ones too. Those in the Dock and those of hidden programs are not among them.
    @MainActor
    static func everywhere() -> [ScreenWindow] {
        let shown = Set((NSWindow.windowNumbers(options: [.allApplications, .allSpaces]) ?? []).map(\.uint32Value))
        return list(.optionAll).filter { shown.contains($0.id) }
    }

    /// The window under a point. Nil: there is none, or something of its own program lies over it, like a menu.
    static func under(_ point: CGPoint) -> ScreenWindow? {
        var above: Set<pid_t> = []
        for (window, layer) in read(.optionOnScreenOnly) where window.frame.contains(point) {
            if layer == 0 { return above.contains(window.pid) ? nil : window }
            above.insert(window.pid)
        }
        return nil
    }

    /// The menu bar, the Dock, panels and the like are on other layers.
    private static func list(_ which: CGWindowListOption) -> [ScreenWindow] { read(which).filter { $0.layer == 0 }.map(\.window) }

    private static func read(_ which: CGWindowListOption) -> [(window: ScreenWindow, layer: Int)] {
        let list = CGWindowListCopyWindowInfo([which, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { window in
            guard let layer = window[kCGWindowLayer as String] as? Int, (window[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let id = window[kCGWindowNumber as String] as? CGWindowID, let pid = window[kCGWindowOwnerPID as String] as? pid_t,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
            return (ScreenWindow(id: id, pid: pid, frame: frame), layer)
        }
    }
}

extension CGRect {
    /// The same place, give or take a few points.
    func isNear(_ other: CGRect, _ slack: CGFloat = 1.5) -> Bool { origin.isNear(other.origin, slack) && size.isNear(other.size, slack) }
}

extension CGPoint {
    func isNear(_ other: CGPoint, _ slack: CGFloat = 1.5) -> Bool { abs(x - other.x) <= slack && abs(y - other.y) <= slack }
}

extension CGSize {
    func isNear(_ other: CGSize, _ slack: CGFloat = 1.5) -> Bool { abs(width - other.width) <= slack && abs(height - other.height) <= slack }
}
