// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit
import ColorSync

/// A display as the user knows it.
struct Display: Equatable, Identifiable, Sendable {
    /// The same every time it is connected.
    let id: String
    /// As macOS calls it.
    let name: String
    /// The one of the Mac itself. Where there is none, or the lid is closed, the main one takes its part.
    let isOwn: Bool
    let isBuiltIn: Bool
    let area: WorkArea

    @MainActor
    static func all() -> [Display] {
        let screens = NSScreen.screens, builtIn = screens.map { CGDisplayIsBuiltin(number($0)) != 0 }, own = builtIn.firstIndex(of: true) ?? 0
        return zip(screens, WorkArea.all()).enumerated().map { place, pair in
            let number = number(pair.0), uuid = CGDisplayCreateUUIDFromDisplayID(number).map { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String }
            return Display(id: uuid ?? String(number), name: pair.0.localizedName, isOwn: place == own, isBuiltIn: builtIn[place], area: pair.1)
        }
    }

    private static func number(_ screen: NSScreen) -> CGDirectDisplayID { screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0 }

    var target: DisplayTarget { isOwn ? .own : .named(id: id, name: name) }

    /// To the left of the main display or above it all places are below zero, and Apple's app Shortcuts does not go there.
    var isOutOfReach: Bool { area.frame.minX < 0 || area.frame.minY < 0 }

    /// Two displays with one and the same picture: for macOS and for the windows they are one.
    @MainActor
    static var isMirrored: Bool { NSScreen.screens.contains { CGDisplayIsInMirrorSet(number($0)) != 0 } }

    /// The one that comes after another, and after the last one the first again.
    static func next(after id: String, _ displays: [Display]) -> Display? {
        guard displays.count > 1, let place = displays.firstIndex(where: { $0.id == id }) else { return nil }
        return displays[(place + 1) % displays.count]
    }
}

/// Which display is meant. Displays come and go, so usually only one of two is named: the one of the Mac, or the one connected to it.
enum DisplayTarget: Codable, Hashable, Sendable {
    case own, connected
    /// One of several.
    case named(id: String, name: String)

    func find(_ displays: [Display]) -> Display? {
        switch self {
        case .own: return displays.first(where: \.isOwn)
        case .connected: return displays.first { !$0.isOwn }
        case .named(let id, let name): return displays.first { $0.id == id } ?? displays.first { !$0.isOwn && $0.name == name }
        }
    }

    /// With several connected displays each of them can be chosen by its name. One that is chosen already stays in the list while it is away.
    static func choices(_ displays: [Display], with chosen: DisplayTarget? = nil) -> [DisplayTarget] {
        let others = displays.filter { !$0.isOwn }
        var all: [DisplayTarget] = [.own, .connected]
        if others.count > 1 { all += others.map { .named(id: $0.id, name: $0.name) } }
        if let chosen, !all.contains(chosen) { all.append(chosen) }
        return all
    }
}

/// How a window stands on the display it goes to.
enum Arrival: String, Codable, CaseIterable, Sendable {
    /// Over the whole free area.
    case fill
    /// In the middle, with the size chosen for it.
    case center
    /// As large as it is, and in the same part of the display.
    case same

    func goal(_ window: ScreenWindow, from old: CGRect, to area: CGRect, size: WindowLayout.Size, gap: Int) -> WindowGoal {
        switch self {
        case .fill: return WindowGoal(window: window, place: WindowLayout.fill.frames(1, in: area, size: size, gap: gap)[0], area: area, hold: .middle)
        case .center: return WindowGoal(window: window, place: WindowLayout.center.frames(1, in: area, size: size, gap: gap)[0], area: area, hold: .middle)
        case .same:
            let extent = CGSize(width: min(window.frame.width, area.width), height: min(window.frame.height, area.height))
            /// The free room on both sides of it is shared as it was.
            func start(_ at: CGFloat, _ length: CGFloat, _ from: CGFloat, _ room: CGFloat, _ to: CGFloat, _ new: CGFloat, _ now: CGFloat) -> CGFloat {
                let share = room > length ? min(max((at - from) / (room - length), 0), 1) : 0.5
                return (to + share * (new - now)).rounded()
            }
            let x = start(window.frame.minX, window.frame.width, old.minX, old.width, area.minX, area.width, extent.width)
            let y = start(window.frame.minY, window.frame.height, old.minY, old.height, area.minY, area.height, extent.height)
            return WindowGoal(window: window, place: CGRect(origin: CGPoint(x: x, y: y), size: extent), area: area, hold: .middle)
        }
    }
}

/// A program whose windows live on one of the displays.
struct AppHome: Codable, Equatable, Identifiable {
    var app: AppRef
    var display: DisplayTarget
    var id: String { app.id }
}
