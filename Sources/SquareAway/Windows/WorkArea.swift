// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit

/// The displays with the area that is free for windows, counted like in the Accessibility interface.
struct WorkArea: Equatable, Sendable {
    var frame: CGRect
    var free: CGRect

    /// As they are now. With every program that opens the Dock may get lower, so nobody keeps this.
    @MainActor
    static func all() -> [WorkArea] {
        guard let height = NSScreen.screens.first?.frame.maxY else { return [] }
        func turned(_ rect: CGRect) -> CGRect { CGRect(x: rect.minX, y: height - rect.maxY, width: rect.width, height: rect.height) }
        return NSScreen.screens.map { WorkArea(frame: turned($0.frame), free: turned($0.visibleFrame)) }
    }

    /// The display with the largest part of a window.
    static func home(of window: CGRect, _ areas: [WorkArea]) -> Int {
        func shared(_ area: WorkArea) -> CGFloat {
            let part = area.frame.intersection(window)
            return part.isNull ? 0 : part.width * part.height
        }
        return areas.indices.max { shared(areas[$0]) < shared(areas[$1]) } ?? 0
    }
}
