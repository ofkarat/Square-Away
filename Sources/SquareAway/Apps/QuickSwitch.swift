// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit

/// One key puts away what is on the screen, silences the Mac and shows something else.
struct QuickSwitch: Codable, Equatable {
    /// What goes: the program in front, certain ones, or everything.
    enum Away: String, Codable, CaseIterable { case front, chosen, all }

    var away = Away.front
    var apps: [AppRef] = []
    /// The programs are closed, not only hidden.
    var closes = false
    var mutes = true
    /// What comes in place of it: a set, or some programs. Neither: whatever was behind.
    var set: UUID?
    var shown: [AppRef] = []
}

/// Carries it out, and brings everything back.
@MainActor
final class Switcher: ObservableObject {
    /// What has been done and can be undone.
    private struct Last { var hidden: Set<String> = [], closed: [AppRef] = [] }

    @Published private(set) var isAway = false
    private let apps: AppsKeeper
    private var last = Last()
    private static let key = "silenced"

    init(apps: AppsKeeper) {
        self.apps = apps
        // Square Away was closed while the Mac was silent: nobody else would remember.
        giveSoundBack()
    }

    func toggle(_ plan: QuickSwitch, sets: [AppSet]) { if isAway, !isUndone { back() } else { go(plan, sets) } }

    /// The user has brought the game back by hand: the next press is a new escape.
    private var isUndone: Bool { last.hidden.union(last.closed.map(\.id)).contains { apps.open.contains($0) && !apps.hidden.contains($0) } }

    private func go(_ plan: QuickSwitch, _ sets: [AppSet]) {
        let set = sets.first { $0.id == plan.set }, shown = set?.apps ?? plan.shown, stays = Set(shown.map(\.id))
        let going: Set<String>
        switch plan.away {
        case .front: going = Set(apps.order.prefix(1))
        case .chosen: going = Set(plan.apps.map(\.id))
        case .all: going = Set(apps.order)
        }
        if plan.mutes { silence() }
        last = Last()
        let list = going.subtracting(stays)
        if plan.closes {
            last.closed = list.filter(apps.open.contains).map { AppRef(id: $0, name: apps.name($0) ?? $0) }
            let closing = last.closed
            // Out of sight at once: closing may take a while.
            _ = apps.hide(only: list)
            Task { _ = await apps.close(closing) }
        } else {
            last.hidden = list
            _ = apps.hide(only: list)
        }
        isAway = true
        journal(J("Quick switch: away %1$ld, instead of them %2$ld", list.count, shown.count))
        Task {
            // A file whose program is open is there already, and a script is not started with every press.
            let files = await Files.open(set?.files.filter { file in file.app.map { !apps.open.contains($0.id) } ?? false } ?? [], inFront: false)
            _ = await apps.open(shown.filter { !files.apps.contains($0.id) })
            if let pages = set?.pages, !pages.isEmpty { _ = await Browsers.open(pages) }
            // The first one is in front.
            for app in shown.reversed() { await apps.bringForward(app.id) }
        }
    }

    func back() {
        giveSoundBack()
        isAway = false
        let last = last
        Task {
            _ = await apps.open(last.closed)
            await apps.bringBack(only: last.hidden)
        }
    }

    // MARK: Sound

    private func silence() {
        guard !DryRun.isOn else { return }
        let outputs = AudioOutputs.audible().filter(AudioOutputs.silence)
        if !outputs.isEmpty { AppPaths.defaults.set(try? JSONEncoder().encode(outputs), forKey: Self.key) }
    }

    /// What the user has changed meanwhile stays as it is.
    private func giveSoundBack() {
        guard let outputs = AppPaths.defaults.data(forKey: Self.key).flatMap({ try? JSONDecoder().decode([SavedOutput].self, from: $0) }) else { return }
        AppPaths.defaults.removeObject(forKey: Self.key)
        for output in outputs { AudioOutputs.giveBack(output) }
    }
}
