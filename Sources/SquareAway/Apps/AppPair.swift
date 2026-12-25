// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// Two programs that change places with one key.
struct AppPair: Codable, Equatable, Identifiable {
    var id = UUID()
    var first: AppRef?
    var second: AppRef?

    var isWhole: Bool { first != nil && second != nil }

    /// Which of the two comes and which goes. "order": the programs with windows on this desktop, from the front to the back.
    /// The one nearer to the front goes; if neither is to be seen, the first one comes.
    func turn(_ order: [String]) -> (comes: AppRef, goes: AppRef?)? {
        guard let first, let second else { return nil }
        switch (order.firstIndex(of: first.id), order.firstIndex(of: second.id)) {
        case (nil, nil): return (first, nil)
        case (let one?, let other?): return one < other ? (second, first) : (first, second)
        case (_?, nil): return (second, first)
        case (nil, _?): return (first, second)
        }
    }
}

/// Carries it out. While one change is on its way, the key does nothing.
@MainActor
final class PairSwitcher {
    /// What it asks macOS and what it tells it, so that the tests can answer instead.
    struct Desk {
        /// The programs with windows on this desktop, from the front to the back.
        var order: () -> [String]
        var isOpen: (String) -> Bool
        var isHere: (String) -> Bool
        /// Opens a closed program and brings back a hidden or a minimized one. False: it could not be opened.
        var show: (String) async -> Bool
        var hide: (String) -> Void
    }

    private let desk: Desk
    private(set) var isBusy = false

    init(_ desk: Desk) { self.desk = desk }

    convenience init(apps: AppsKeeper) {
        self.init(Desk(order: { apps.order }, isOpen: { apps.open.contains($0) }, isHere: { apps.place(of: $0) != nil }, show: { await apps.bringForward($0) }, hide: { _ = apps.hide(only: [$0]) }))
    }

    /// "missing": the program that is not on this Mac any more.
    func press(_ pair: AppPair, missing: @escaping (AppRef) -> Void) {
        guard !isBusy, let turn = pair.turn(desk.order()) else { return }
        isBusy = true
        journal(J("Two programs: %@ comes", turn.comes.name))
        Task {
            defer { isBusy = false }
            @MainActor func hide() { if let old = turn.goes { desk.hide(old.id) } }
            // One that is open comes first and the other goes after it, so that nothing else flashes up between them.
            // One that is closed takes its time: the other does not wait for it.
            let isOpen = desk.isOpen(turn.comes.id)
            if !isOpen {
                guard desk.isHere(turn.comes.id) else { return missing(turn.comes) }
                hide()
            }
            guard await desk.show(turn.comes.id) else { return missing(turn.comes) }
            guard isOpen else { return }
            for _ in 0..<40 where desk.order().first != turn.comes.id { try? await Task.sleep(nanoseconds: 15_000_000) }
            hide()
        }
    }
}
