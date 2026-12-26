// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import CoreGraphics
import Foundation

/// Where in its place a window stands that does not fill it. macOS does the same with its own keys: at the edge the place shares with
/// the display, and in the middle where it shares both edges or none.
struct Hold: Equatable, Sendable {
    enum Side: Sendable { case start, middle, end }
    var x: Side, y: Side

    static let middle = Hold(x: .middle, y: .middle)
    /// The corner where the title bar begins.
    static let corner = Hold(x: .start, y: .start)

    init(x: Side, y: Side) { (self.x, self.y) = (x, y) }

    /// "room": what the places of the display fill together.
    init(_ place: CGRect, in room: CGRect) {
        func side(_ first: CGFloat, _ last: CGFloat) -> Side { (abs(first) <= 1) == (abs(last) <= 1) ? .middle : abs(first) <= 1 ? .start : .end }
        self.init(x: side(place.minX - room.minX, place.maxX - room.maxX), y: side(place.minY - room.minY, place.maxY - room.maxY))
    }
}

/// A window and the place it is to take.
struct WindowGoal: Equatable, Sendable {
    let window: ScreenWindow
    var place: CGRect
    /// The free area of the display: a window too large for its place stays within it. Nil: the place counts, whatever is around it.
    var area: CGRect?
    var hold = Hold.corner
    /// The command of macOS for this place. Nil: there is none, or it is not wanted.
    var command: String?

    /// The window comes from another display.
    var isAbroad: Bool { area.map { !$0.contains(CGPoint(x: window.frame.midX, y: window.frame.midY)) } ?? false }

    /// Where a window of this size begins. Some never change theirs: they get their place all the same.
    func origin(for size: CGSize) -> CGPoint {
        guard !size.isNear(place.size) else { return place.origin }
        func start(_ side: Hold.Side, _ from: CGFloat, _ to: CGFloat, _ length: CGFloat, _ first: CGFloat?, _ last: CGFloat?) -> CGFloat {
            let start = side == .start ? from : side == .end ? to - length : ((from + to - length) / 2).rounded()
            guard let first, let last else { return start }
            return max(first, min(start, last - length))
        }
        return CGPoint(x: start(hold.x, place.minX, place.maxX, size.width, area?.minX, area?.maxX), y: start(hold.y, place.minY, place.maxY, size.height, area?.minY, area?.maxY))
    }

    /// The window stands where it belongs, whatever size it has.
    func isReached(by frame: CGRect) -> Bool { frame.origin.isNear(origin(for: frame.size), 5) }

    /// It fills its place as well, or even more of the display: next to a narrow neighbour macOS leaves nothing free.
    func isFilled(by frame: CGRect) -> Bool { isReached(by: frame) && frame.width > place.width - 1.5 && frame.height > place.height - 1.5 }

    /// The same for a window that never gets smaller than "least", and always as a whole within the area.
    func frame(atLeast least: CGSize, in area: CGRect) -> CGRect {
        let size = CGSize(width: max(place.width, least.width), height: max(place.height, least.height)), origin = origin(for: size)
        return CGRect(x: max(area.minX, min(origin.x, area.maxX - size.width)), y: max(area.minY, min(origin.y, area.maxY - size.height)), width: size.width, height: size.height)
    }
}

/// What has become of the windows that were told where to go.
struct Moved: Equatable, Sendable {
    var there: Set<CGWindowID> = []
    /// Sheets, dialogs and palettes: they stay with the window they belong to.
    var spared: Set<CGWindowID> = []
}

/// Brings windows to their places through the shortcut. All windows go at once; what has not worked is tried again, because
/// a program may round the size or need a moment. Plain logic around two questions, so that the tests can answer them.
struct ShortcutMover {
    var windows: () -> [ScreenWindow] = ScreenWindow.all
    /// Nil: there is no answer.
    var run: ([WindowShortcut.Step]) -> [String]? = WindowShortcut.run
    var rest: (Double) -> Void = { Thread.sleep(forTimeInterval: $0) }

    private struct Tries {
        var sizes = 0, moves = 0
        /// How large the window was before it was last told its size.
        var old: CGSize?
        /// It has given what it can and is asked for no other size.
        var isFinal = false
    }

    /// Nil: the shortcut does not answer. Otherwise the windows that stand where they were told.
    func move(_ goals: [WindowGoal]) -> Set<CGWindowID>? {
        guard var seen = run([]) else { return nil }
        var tries: [CGWindowID: Tries] = [:]
        for round in 0..<7 {
            // First to the corner, because near an edge macOS cuts the size. A window too large for its corner is made smaller first,
            // so every other round goes the other way.
            let movesFirst = round.isMultiple(of: 2), now = windows()
            var sizes: [WindowShortcut.Step] = [], moves: [WindowShortcut.Step] = [], isStale = false
            for goal in goals {
                guard let window = now.first(where: { $0.id == goal.window.id }) else { continue }
                let frame = window.frame
                var done = tries[window.id] ?? Tries()
                // At its corner a window has room enough: if it has changed there, it has given what it can. If it has not changed twice, it never will.
                // One from another display may have been cut at the borders of the old one: it is asked again.
                if frame.origin.isNear(goal.place.origin), done.sizes > 1 || !goal.isAbroad && done.old.map({ !$0.isNear(frame.size) }) == true { done.isFinal = true }
                let needsSize = !frame.size.isNear(goal.place.size) && !done.isFinal && done.sizes < 3
                let target = needsSize ? goal.place.origin : goal.origin(for: frame.size)
                let needsMove = !frame.origin.isNear(target) && done.moves < 5
                guard needsSize || needsMove else { continue }
                guard let place = Self.place(of: window, among: now, in: seen) else { isStale = true; continue }
                // After the first step the window is known by its new place or size. If it has not obeyed exactly, the second one is left out and comes again.
                let line = seen[place]
                if needsMove { moves.append(.init(n: place + 1, at: needsSize && !movesFirst ? Self.line(line, size: goal.place.size) : line, what: .move, CGRect(origin: target, size: .zero))) }
                if needsSize { sizes.append(.init(n: place + 1, at: needsMove && movesFirst ? Self.line(line, origin: target) : line, what: .size, goal.place)) }
                if needsMove { done.moves += 1 }
                if needsSize { (done.sizes, done.old) = (done.sizes + 1, frame.size) }
                tries[window.id] = done
            }
            if sizes.isEmpty, moves.isEmpty, !isStale { break }
            guard let answer = run(movesFirst ? moves + sizes : sizes + moves) else { return nil }
            seen = answer
            settle()
        }
        let now = windows()
        return Set(goals.filter { goal in now.contains { $0.id == goal.window.id && goal.isReached(by: $0.frame) } }.map(\.window.id))
    }

    /// Until the windows have stopped moving.
    private func settle() {
        var last = windows()
        for _ in 0..<8 {
            rest(0.04)
            let now = windows()
            if now == last { return }
            last = now
        }
    }

    /// Which line of the answer is about a window. Several windows may stand at one place: then their order decides.
    static func place(of window: ScreenWindow, among all: [ScreenWindow], in lines: [String]) -> Int? {
        let before = all.prefix { $0.id != window.id }.filter { $0.frame.isNear(window.frame) }.count
        let same = lines.indices.filter { frame(lines[$0])?.isNear(window.frame) == true }
        return same.indices.contains(before) ? same[before] : same.last
    }

    /// "205|98|1103|728". In some languages the fractions come with a comma.
    static func frame(_ line: String) -> CGRect? {
        let parts = line.split(separator: "|").compactMap { Double($0.replacingOccurrences(of: ",", with: ".")) }
        return parts.count == 4 ? CGRect(x: parts[0], y: parts[1], width: parts[2], height: parts[3]) : nil
    }

    /// The same window at another place or with another size.
    private static func line(_ line: String, origin: CGPoint? = nil, size: CGSize? = nil) -> String {
        var parts = line.split(separator: "|").map(String.init)
        guard parts.count == 4 else { return line }
        if let origin { parts.replaceSubrange(0..<2, with: [String(Int(origin.x)), String(Int(origin.y))]) }
        if let size { parts.replaceSubrange(2..<4, with: [String(Int(size.width)), String(Int(size.height))]) }
        return parts.joined(separator: "|")
    }
}

/// The same with the full permission: directly and at once.
enum DirectMover {
    static func move(_ goals: [WindowGoal]) -> Moved {
        cross(goals)
        var moved = Moved(there: tile(goals))
        func go(_ goals: [WindowGoal], _ now: [ScreenWindow]) {
            for (pid, goals) in Dictionary(grouping: goals, by: \.window.pid) {
                // No answer at all: the program is busy.
                guard var open = AXWindow.all(pid)?.filter({ !$0.isMinimized }) else { continue }
                AXWindow.withoutAnimation(pid) {
                    for goal in goals {
                        let frame = now.first { $0.id == goal.window.id }?.frame ?? goal.window.frame
                        guard let index = AXWindow.find(goal.window.id, frame, open), open[index].isOrdinary else { moved.spared.insert(goal.window.id); continue }
                        open.remove(at: index).place(goal)
                    }
                }
            }
            let now = ScreenWindow.all()
            moved.there.formUnion(goals.filter { goal in now.contains { $0.id == goal.window.id && goal.isReached(by: $0.frame) } }.map(\.window.id))
        }
        let rest = goals.filter { !moved.there.contains($0.window.id) }
        go(rest, ScreenWindow.all())
        // Among many programs one may have been busy just then.
        let late = rest.filter { !moved.there.contains($0.window.id) && !moved.spared.contains($0.window.id) }
        if !late.isEmpty {
            usleep(250_000)
            go(late, ScreenWindow.all())
        }
        return moved
    }

    /// Windows from another display go over first, all of them. For a moment macOS still takes them for windows of the old one: it cuts their size
    /// at its borders, and its commands count with its places.
    static func cross(_ goals: [WindowGoal]) {
        var count = 0
        for (pid, goals) in Dictionary(grouping: goals.filter(\.isAbroad), by: \.window.pid) {
            guard let open = AXWindow.all(pid) else { continue }
            AXWindow.withoutAnimation(pid) {
                for goal in goals {
                    guard let index = AXWindow.find(goal.window.id, goal.window.frame, open), open[index].isOrdinary, !open[index].isMinimized else { continue }
                    open[index].cross(goal)
                    count += 1
                }
            }
        }
        if count > 0 { usleep(200_000) }
    }

    /// Where macOS has a command for a place, it does it itself, as if the user had pressed its keys. Then it knows that the window is tiled:
    /// it takes the windows next to it into account, and a window that is pulled away gets its old size back. The windows that have gone.
    private static func tile(_ goals: [WindowGoal]) -> Set<CGWindowID> {
        var told: [CGWindowID: (goal: WindowGoal, isElastic: Bool)] = [:]
        for (pid, goals) in Dictionary(grouping: goals.filter { $0.command != nil && !$0.window.frame.isNear($0.place) }, by: \.window.pid) {
            guard let menu = SystemTiles.Menu(pid), let open = AXWindow.all(pid) else { continue }
            // The front one last: the program goes on working in it.
            for goal in goals.reversed() {
                guard let command = goal.command, let index = AXWindow.find(goal.window.id, goal.window.frame, open), open[index].isOrdinary, !open[index].isMinimized else { continue }
                let isElastic = open[index].isElastic
                // One that never changes its size and stands there already has nothing to do.
                if goal.isReached(by: goal.window.frame), !isElastic { continue }
                if open[index].becomeMain(), menu.press(command) { told[goal.window.id] = (goal, isElastic) }
            }
        }
        guard !told.isEmpty else { return [] }
        // They glide there, and that takes a good half of a second.
        let start = Date()
        var last: [ScreenWindow] = [], still = 0
        while still < 4 || last.contains(where: { told[$0.id]?.goal.window.frame.isNear($0.frame) == true }) && Date().timeIntervalSince(start) < 1, Date().timeIntervalSince(start) < 3 {
            usleep(50_000)
            let now = ScreenWindow.all().filter { told[$0.id] != nil }
            still = now == last ? still + 1 : 0
            last = now
        }
        // On its own display macOS may know better. One from another display has to be where it was sent.
        return Set(last.filter { window in
            guard let (goal, isElastic) = told[window.id] else { return false }
            return goal.isFilled(by: window.frame) || !isElastic && goal.isReached(by: window.frame) || !goal.isAbroad && !goal.window.frame.isNear(window.frame)
        }.map(\.id))
    }

    /// Minimized windows come back, so that they can be arranged with the others.
    static func bringBack(_ pids: [pid_t]) {
        let windows = pids.flatMap { AXWindow.all($0) ?? [] }.filter { $0.isOrdinary && $0.isMinimized }
        guard !windows.isEmpty else { return }
        for window in windows { window.bringBack() }
        usleep(400_000)
    }

    /// Windows in full screen come back to the desktop they have come from, each to its old place. The number of those that have.
    /// "only": the others stay in full screen.
    static func leaveFullScreen(_ pids: Set<pid_t>, only ids: Set<CGWindowID>? = nil) -> Int {
        var left: [AXWindow] = []
        for pid in pids {
            // A program may have several: after one has left, the next one may be its main window.
            for _ in 0..<8 {
                guard let window = AXWindow.fullScreen(pid, only: ids), window.leaveFullScreen() else { break }
                left.append(window)
            }
        }
        guard !left.isEmpty else { return 0 }
        // They glide back from desktops of their own. Until every one of them is a usual window again and stands still:
        var last: [ScreenWindow?] = [], still = 0
        for _ in 0..<30 where still < 3 {
            usleep(100_000)
            let front = ScreenWindow.all()
            let now = left.map { window -> ScreenWindow? in
                guard let shown = front.first(where: { $0.id == window.id }), window.isOrdinary, window.frame?.isNear(shown.frame, 3) == true else { return nil }
                return shown
            }
            still = now == last && !now.contains(nil) ? still + 1 : 0
            last = now
        }
        return left.count
    }

    /// The other way round, one after another.
    static func goFullScreen(_ windows: [ScreenWindow]) {
        for window in windows {
            guard let open = AXWindow.all(window.pid), let index = AXWindow.find(window.id, window.frame, open) else { continue }
            open[index].goFullScreen()
            for _ in 0..<40 where !open[index].isFullScreen { usleep(50_000) }
        }
    }

    /// The names of the windows, for the layouts that are to be put back later.
    static func titles(_ windows: [ScreenWindow]) -> [CGWindowID: String] {
        var titles: [CGWindowID: String] = [:]
        for (pid, windows) in Dictionary(grouping: windows, by: \.pid) {
            var open = AXWindow.all(pid) ?? []
            for window in windows {
                guard let index = AXWindow.find(window.id, window.frame, open) else { continue }
                titles[window.id] = open.remove(at: index).title
            }
        }
        return titles
    }
}
