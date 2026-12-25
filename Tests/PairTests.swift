// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// Programs and their windows, the way macOS would answer.
@MainActor private final class FakeDesk {
    enum State { case seen, hidden, minimized, closed, gone }

    /// From the front to the back.
    var order: [String]
    var states: [String: State] = [:]
    var log: [String] = []
    /// A program takes its time to open.
    var pause: UInt64 = 0

    init(_ order: [String], _ others: [String: State] = [:]) {
        self.order = order
        states = others
        for app in order { states[app] = .seen }
    }

    var desk: PairSwitcher.Desk {
        .init(order: { self.order }, isOpen: { ![.closed, .gone].contains(self.states[$0] ?? .gone) }, isHere: { self.states[$0] != .gone }, show: { app in
            self.log.append("show " + app)
            try? await Task.sleep(nanoseconds: self.pause)
            guard self.states[app] != .gone else { return false }
            self.states[app] = .seen
            self.order = [app] + self.order.filter { $0 != app }
            return true
        }, hide: { app in
            self.log.append("hide " + app)
            self.states[app] = .hidden
            self.order.removeAll { $0 == app }
        })
    }
}

@MainActor func pairTests() async {
    let mail = AppRef(id: "mail", name: "Mail"), notes = AppRef(id: "notes", name: "Notes"), pair = AppPair(first: mail, second: notes)

    await test("a pair: the one nearer to the front goes, the other comes; with neither in sight the first one comes") {
        @MainActor func turn(_ order: [String]) -> [String?] { let turn = pair.turn(order); return [turn?.comes.id, turn?.goes?.id] }
        equal(turn(["mail", "notes"]), ["notes", "mail"]); equal(turn(["film", "notes", "chat", "mail"]), ["mail", "notes"], "others lie over them")
        equal(turn(["film", "mail"]), ["notes", "mail"]); equal(turn(["notes"]), ["mail", "notes"])
        equal(turn([]), ["mail", nil]); equal(turn(["film"]), ["mail", nil])
        for part in [AppPair(), AppPair(first: mail), AppPair(second: notes)] { expect(!part.isWhole && part.turn(["mail", "notes"]) == nil, "not filled in yet") }
    }
    /// Presses the key and waits: what was done, and the desktop after it.
    @MainActor func press(_ fake: FakeDesk, _ switcher: PairSwitcher? = nil, missing: @escaping (AppRef) -> Void = { _ in }) async -> [String] {
        let switcher = switcher ?? PairSwitcher(fake.desk)
        fake.log = []
        switcher.press(pair, missing: missing)
        expect(await until { !switcher.isBusy })
        return fake.log
    }
    await test("an open one comes first, and then the other goes: nothing flashes up between them") {
        let fake = FakeDesk(["mail", "notes", "film"]), switcher = PairSwitcher(fake.desk)
        equal(await press(fake, switcher), ["show notes", "hide mail"]); equal(fake.order, ["notes", "film"])
        equal(await press(fake, switcher), ["show mail", "hide notes"], "and back, although it is hidden"); equal(fake.order, ["mail", "film"])
    }
    await test("a hidden and a minimized one come back, a closed one opens and nobody waits for it") {
        for state in [FakeDesk.State.hidden, .minimized] {
            let fake = FakeDesk(["mail", "film"], ["notes": state])
            equal(await press(fake), ["show notes", "hide mail"], "\(state)"); equal(fake.order, ["notes", "film"])
        }
        let fake = FakeDesk(["film", "mail"], ["notes": .closed])
        equal(await press(fake), ["hide mail", "show notes"]); equal(fake.order, ["notes", "film"])
    }
    await test("neither is to be seen: only the first one comes") {
        for state in [FakeDesk.State.hidden, .minimized, .closed] {
            let fake = FakeDesk(["film"], ["mail": state, "notes": .hidden])
            equal(await press(fake), ["show mail"], "\(state)"); equal(fake.order, ["mail", "film"])
        }
    }
    await test("one that is not on this Mac any more: it is named, and the other one stays") {
        let fake = FakeDesk(["mail"], ["notes": .gone])
        var missing: [String] = []
        equal(await press(fake) { missing.append($0.name) }, []); equal(missing, ["Notes"]); equal(fake.order, ["mail"])
    }
    await test("while one change is on its way another press begins nothing") {
        let fake = FakeDesk(["mail", "notes"]), switcher = PairSwitcher(fake.desk)
        fake.pause = 60_000_000
        switcher.press(pair) { _ in }
        for _ in 0..<5 { switcher.press(pair) { _ in }; try await Task.sleep(nanoseconds: 5_000_000) }
        expect(await until { !switcher.isBusy }); equal(fake.log, ["show notes", "hide mail"])
    }
}
