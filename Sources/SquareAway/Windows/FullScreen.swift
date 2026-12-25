// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import CoreGraphics

/// Windows in full screen. Each of them has a desktop of its own, and macOS does not say which ones those are; but it says where every
/// window stands, and that is enough: over the place of the Dock, or under a strip with its title and tools.
struct FullScreen {
    private(set) var windows: [ScreenWindow] = []
    /// They and their strips, and whatever is only as large as the display, like some games: none of it is arranged.
    private(set) var fixed: Set<CGWindowID> = []

    /// "all": the windows of all desktops. "front": those that are to be seen now.
    init(_ all: [ScreenWindow], front: [ScreenWindow], _ areas: [WorkArea]) {
        guard !areas.isEmpty else { return }
        var large: [ScreenWindow] = []
        for window in all {
            let area = areas[WorkArea.home(of: window.frame, areas)], frame = window.frame
            guard abs(frame.maxY - area.frame.maxY) <= Self.slack, frame.minX >= area.frame.minX - Self.slack, frame.maxX <= area.frame.maxX + Self.slack else { continue }
            let strips = all.filter { Self.isStrip($0, over: window, area) }
            // With the Dock out of sight a usual window reaches the lower edge too: then only the strip tells the difference.
            let isOverDock = frame.minY <= area.free.minY + Self.slack && !area.free.insetBy(dx: -Self.slack, dy: -Self.slack).contains(frame)
            guard isOverDock || !strips.isEmpty else { continue }
            large.append(window)
            fixed.formUnion([window.id] + strips.map(\.id))
        }
        // Where other windows are to be seen beside it, a large window has no desktop of its own. What a program keeps beyond the displays nobody sees.
        func display(_ window: ScreenWindow) -> Int { WorkArea.home(of: window.frame, areas) }
        let others = front.filter { window in !fixed.contains(window.id) && areas.contains { $0.frame.intersects(window.frame) } }
        let shown = Set(front.map(\.id)), shared = Set(others.map(display))
        windows = large.filter { !shown.contains($0.id) || !shared.contains(display($0)) }
    }

    /// As wide as the window, of the same program, and between the upper edge of the display and the window.
    private static func isStrip(_ strip: ScreenWindow, over window: ScreenWindow, _ area: WorkArea) -> Bool {
        let top = area.frame.minY
        return strip.pid == window.pid && strip.id != window.id && strip.frame.height <= highestStrip && window.frame.minY - top <= highestStrip
            && abs(strip.frame.minX - window.frame.minX) <= slack && abs(strip.frame.width - window.frame.width) <= slack
            && strip.frame.minY - top <= highestMenuBar && strip.frame.maxY >= window.frame.minY - slack
    }

    private static let slack: CGFloat = 1.5, highestStrip: CGFloat = 220, highestMenuBar: CGFloat = 60
}
