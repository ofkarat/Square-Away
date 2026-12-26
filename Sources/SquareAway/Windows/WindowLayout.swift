// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// How the windows of one display stand. Plain arithmetic: the tests need no windows.
enum WindowLayout: String, Codable, CaseIterable {
    case center, fill
    case left, right, top, bottom
    case topLeft, topRight, bottomLeft, bottomRight
    case leftRight, rightLeft, topBottom, bottomTop, corners
    case columns, grid, cascade

    /// Every window gets the same place. A single program may have such a place of its own.
    static let same: [WindowLayout] = [.center, .fill, .left, .right, .top, .bottom, .topLeft, .topRight, .bottomLeft, .bottomRight]
    /// The windows share the display.
    static let shared: [WindowLayout] = [.leftRight, .rightLeft, .topBottom, .bottomTop, .corners, .columns, .grid, .cascade]

    /// The size of a window for "Center" and "Cascade", as parts of the free area.
    struct Size: Codable, Equatable {
        var width = 0.82
        var height = 0.88
        static let range = 0.3...1.0
    }

    var hasSize: Bool { self == .center || self == .cascade }

    /// The space between the windows. Nil: as macOS does it with its own keys.
    static let gaps: [Int?] = [nil, 0, 8, 16, 24]
    /// In "Columns" no window is narrower than a quarter of the display.
    static let mostColumns = 4
    private static let step: CGFloat = 30

    /// One place for each window. The y axis points down.
    func frames(_ count: Int, in area: CGRect, size: Size, gap: Int) -> [CGRect] {
        guard count > 0 else { return [] }
        let gap = CGFloat(gap)
        let room = area.insetBy(dx: gap, dy: gap)
        let halves = Self.table(2, columns: 2, room, gap), floors = Self.table(2, columns: 1, room, gap), quarters = Self.table(4, columns: 2, room, gap)
        /// More windows than places: they lie on one another in turn.
        func deal(_ places: [CGRect]) -> [CGRect] { (0..<count).map { places[$0 % places.count] } }
        switch self {
        case .center: return deal([Self.middle(room, size)])
        case .fill: return deal([room])
        case .left: return deal([halves[0]])
        case .right: return deal([halves[1]])
        case .top: return deal([floors[0]])
        case .bottom: return deal([floors[1]])
        case .topLeft: return deal([quarters[0]])
        case .topRight: return deal([quarters[1]])
        case .bottomLeft: return deal([quarters[2]])
        case .bottomRight: return deal([quarters[3]])
        case .leftRight: return deal(halves)
        case .rightLeft: return deal(halves.reversed())
        case .topBottom: return deal(floors)
        case .bottomTop: return deal(floors.reversed())
        case .corners: return deal(quarters)
        case .columns: return Self.table(count, columns: min(count, Self.mostColumns), room, gap)
        case .grid: return Self.table(count, columns: Self.columns(for: count, room), room, gap)
        case .cascade:
            let first = Self.middle(room, size)
            // As many steps as fit; then again from the beginning.
            let steps = max(1, min(count, 1 + Int(min(room.width - first.width, room.height - first.height) / Self.step)))
            let start = CGPoint(x: first.minX - CGFloat(steps - 1) * Self.step / 2, y: first.minY - CGFloat(steps - 1) * Self.step / 2)
            return (0..<count).map { index in
                let shift = CGFloat(index % steps) * Self.step
                return CGRect(x: (start.x + shift).rounded(), y: (start.y + shift).rounded(), width: first.width, height: first.height)
            }
        }
    }

    /// Which place of its own this is, if it is one: one of two next to each other is "Left".
    static func single(_ place: CGRect, in area: CGRect, gap: Int) -> WindowLayout? {
        same.first { $0 != .center && $0.frames(1, in: area, size: .init(), gap: gap)[0] == place }
    }

    /// Where in one of these places a window stands that cannot fill it. In the cascade the title bars show one after another.
    func hold(_ place: CGRect, in area: CGRect, gap: Int) -> Hold {
        switch self {
        case .center: return .middle
        case .cascade: return .corner
        default: return Hold(place, in: area.insetBy(dx: CGFloat(gap), dy: CGFloat(gap)))
        }
    }

    /// Exactly where "Center" of macOS puts a window, so that nothing moves when both are used. The Dock is seldom as high as a whole
    /// number of points, and macOS counts with the rest: when an odd number is left over, it comes to the same place with it and without.
    static func middle(_ room: CGRect, _ size: Size) -> CGRect {
        let width = (room.width * size.width).rounded()
        var height = (room.height * size.height).rounded()
        if height < room.height, Int(room.height - height).isMultiple(of: 2) { height -= 1 }
        return CGRect(x: (room.midX - width / 2).rounded(), y: (room.midY - height / 2).rounded(), width: width, height: height)
    }

    /// So many columns that a window is about as wide as a sheet turned on its side.
    private static func columns(for count: Int, _ room: CGRect) -> Int {
        func badness(_ columns: Int) -> CGFloat {
            let rows = (count + columns - 1) / columns
            let ratio = (room.width / CGFloat(columns)) / (room.height / CGFloat(rows))
            return abs(log(ratio / 1.35)) + CGFloat(columns * rows - count) * 0.2
        }
        return (1...count).min { badness($0) < badness($1) } ?? 1
    }

    /// Rows from top to bottom; the last one is as wide as the others even when it has fewer windows.
    private static func table(_ count: Int, columns: Int, _ room: CGRect, _ gap: CGFloat) -> [CGRect] {
        let rows = (count + columns - 1) / columns
        return (0..<count).map { index in
            let row = index / columns, column = index % columns
            let inRow = row == rows - 1 ? count - row * columns : columns
            func across(_ number: Int) -> CGFloat { (room.minX + (room.width + gap) * CGFloat(number) / CGFloat(inRow)).rounded() }
            // An odd point more goes to the lower row, as in macOS.
            func down(_ number: Int) -> CGFloat { (room.minY + (room.height + gap) * CGFloat(number) / CGFloat(rows) - 0.5).rounded(.up) }
            let x = across(column), y = down(row)
            return CGRect(x: x, y: y, width: across(column + 1) - gap - x, height: down(row + 1) - gap - y)
        }
    }
}

/// A program whose windows have a place of their own; without a layout they stay where they are.
struct AppPlace: Codable, Equatable, Identifiable {
    var app: AppRef
    var layout: WindowLayout?
    var id: String { app.id }
}

/// A window put down as it stands, to be put back later.
struct WindowRecord: Codable, Equatable {
    var app: String
    var title: String
    /// Among the windows of its program.
    var number: Int
    var frame: CGRect
    /// The free area of the display it stood on.
    var area: CGRect

    /// The place on a display with another size: everything keeps its share.
    func frame(in new: CGRect) -> CGRect {
        guard new != area, area.width > 0, area.height > 0 else { return frame }
        let x = new.width / area.width, y = new.height / area.height
        return CGRect(x: (new.minX + (frame.minX - area.minX) * x).rounded(), y: (new.minY + (frame.minY - area.minY) * y).rounded(),
                      width: (frame.width * x).rounded(), height: (frame.height * y).rounded())
    }
}

/// All windows of one moment under a name.
struct SavedLayout: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var date: Date
    var displays: [CGRect]
    var windows: [WindowRecord]

    /// Where a window belongs now: on the same display exactly there, on another one in the same share of it.
    func frame(of window: WindowRecord, on areas: [WorkArea]) -> CGRect {
        let old = displays.map { WorkArea(frame: $0, free: $0) }
        guard !areas.isEmpty, !old.isEmpty else { return window.frame }
        let display = old[WorkArea.home(of: window.frame, old)].frame
        return areas.contains { $0.frame == display } ? window.frame : window.frame(in: areas[WorkArea.home(of: window.frame, areas)].free)
    }

    /// Which open window takes which place: first by the title, then by the order.
    func match(_ open: [(app: String, title: String)]) -> [Int?] {
        var free = Array(windows.indices), result = [Int?](repeating: nil, count: open.count)
        func take(_ index: Int, where fits: (WindowRecord) -> Bool) {
            guard result[index] == nil, let place = free.firstIndex(where: { fits(windows[$0]) }) else { return }
            result[index] = free.remove(at: place)
        }
        for index in open.indices where !open[index].title.isEmpty { take(index) { $0.app == open[index].app && $0.title == open[index].title } }
        for index in open.indices { take(index) { $0.app == open[index].app } }
        return result
    }
}
