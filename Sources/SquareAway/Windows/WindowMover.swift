// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import CoreGraphics
import Foundation

/// A window and the place it is to take.
struct WindowGoal: Equatable, Sendable {
    let window: ScreenWindow
    var place: CGRect
    /// A window that cannot take the size stands in the middle of the place, not at its corner.
    var isCentered = false

    func origin(for size: CGSize) -> CGPoint {
        guard isCentered, !size.isNear(place.size) else { return place.origin }
        return CGPoint(x: max(0, (place.midX - size.width / 2).rounded()), y: (place.midY - size.height / 2).rounded())
    }

    /// Where a window stands that never gets smaller than "least": at the corner of a place too small for it, and as a whole in the area.
    func frame(atLeast least: CGSize, in area: CGRect) -> CGRect {
        let size = CGSize(width: max(place.width, least.width), height: max(place.height, least.height)), corner = origin(for: size)
        return CGRect(origin: CGPoint(x: max(area.minX, min(corner.x, area.maxX - size.width)), y: max(area.minY, min(corner.y, area.maxY - size.height))), size: size)
    }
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
                let frame = window.frame, done = tries[window.id] ?? Tries()
                // At its corner a window has room enough: if it has changed there, it has given what it can.
                let isWilling = done.sizes < 3 && !(frame.origin.isNear(goal.place.origin) && done.old.map { !$0.isNear(frame.size) } == true)
                let needsSize = !frame.size.isNear(goal.place.size) && isWilling
                let target = needsSize ? goal.place.origin : goal.origin(for: frame.size)
                let needsMove = !frame.origin.isNear(target) && done.moves < 5
                guard needsSize || needsMove else { continue }
                guard let place = Self.place(of: window, among: now, in: seen) else { isStale = true; continue }
                // After the first step the window is known by its new place or size. If it has not obeyed exactly, the second one is left out and comes again.
                let line = seen[place]
                if needsMove { moves.append(.init(n: place + 1, at: needsSize && !movesFirst ? Self.line(line, size: goal.place.size) : line, what: .move, CGRect(origin: target, size: .zero))) }
                if needsSize { sizes.append(.init(n: place + 1, at: needsMove && movesFirst ? Self.line(line, origin: target) : line, what: .size, goal.place)) }
                tries[window.id] = Tries(sizes: done.sizes + (needsSize ? 1 : 0), moves: done.moves + (needsMove ? 1 : 0), old: needsSize ? frame.size : done.old)
            }
            if sizes.isEmpty, moves.isEmpty, !isStale { break }
            guard let answer = run(movesFirst ? moves + sizes : sizes + moves) else { return nil }
            seen = answer
            settle()
        }
        let now = windows()
        return Set(goals.filter { goal in now.contains { $0.id == goal.window.id && $0.frame.origin.isNear(goal.origin(for: $0.frame.size), 5) } }.map(\.window.id))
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
    static func move(_ goals: [WindowGoal]) -> Set<CGWindowID> {
        for (pid, goals) in Dictionary(grouping: goals, by: \.window.pid) {
            var open = (AXWindow.all(pid) ?? []).filter { !$0.isMinimized && $0.isOrdinary }
            AXWindow.withoutAnimation(pid) {
                for goal in goals {
                    guard let index = open.firstIndex(where: { $0.frame?.isNear(goal.window.frame, 3) == true }) else { continue }
                    open.remove(at: index).place(goal)
                }
            }
        }
        let now = ScreenWindow.all()
        return Set(goals.filter { goal in now.contains { $0.id == goal.window.id && $0.frame.origin.isNear(goal.origin(for: $0.frame.size), 5) } }.map(\.window.id))
    }

    /// Minimized windows come back, so that they can be arranged with the others.
    static func bringBack(_ pids: [pid_t]) {
        let windows = pids.flatMap { AXWindow.all($0) ?? [] }.filter { $0.isOrdinary && $0.isMinimized }
        guard !windows.isEmpty else { return }
        for window in windows { window.bringBack() }
        usleep(400_000)
    }

    /// Windows in full screen come back to the desktop they have come from, each to its old place. The number of those that have.
    static func leaveFullScreen(_ pids: Set<pid_t>, on areas: [WorkArea]) -> Int {
        var done = 0
        for pid in pids {
            // A program may have several: after one has left, the next one may be its main window.
            for _ in 0..<8 {
                guard let window = AXWindow.fullScreen(pid), window.leaveFullScreen() else { break }
                done += 1
            }
        }
        guard done > 0 else { return 0 }
        // When their own desktop was in front, they slide back from it. Until they stand still:
        var last: [ScreenWindow] = []
        for _ in 0..<20 {
            let now = ScreenWindow.all()
            if now == last, now.contains(where: { pids.contains($0.pid) }), FullScreen(now, front: now, areas).windows.isEmpty { break }
            last = now
            usleep(100_000)
        }
        return done
    }

    /// The names of the windows, for the layouts that are to be put back later.
    static func titles(_ windows: [ScreenWindow]) -> [CGWindowID: String] {
        var titles: [CGWindowID: String] = [:]
        for (pid, windows) in Dictionary(grouping: windows, by: \.pid) {
            var open = AXWindow.all(pid) ?? []
            for window in windows {
                guard let index = open.firstIndex(where: { $0.frame?.isNear(window.frame, 3) == true }) else { continue }
                titles[window.id] = open.remove(at: index).title
            }
        }
        return titles
    }
}
