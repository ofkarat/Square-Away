// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

@MainActor func tourTests() async {
    let list = ["One", "Two", "Three"].map { AppRef(id: "com.example." + $0, name: $0) }

    await test("one program after another, and the rules are silent meanwhile") {
        let name = "com.ofkarat.squareaway.tests.tour", defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        defer { defaults.removePersistentDomain(forName: name) }
        let keeper = Housekeeper(settings: Settings(defaults: defaults), defaults: defaults), tour = keeper.tour
        var stops: [String] = [], tasks = 0
        let watching = tour.$stop.sink { if let stop = $0 { stops.append("\(stop.number)/\(stop.count) \(stop.app.name)") } }
        defer { watching.cancel() }
        keeper.planner.add(PlannedTask(action: .hide, apps: [list[0]], date: Date(), event: RuleEvent(kind: .opened, app: list[0])))
        keeper.planner.perform = { _ in tasks += 1 }
        keeper.takeTour(list); keeper.takeTour(list)
        for _ in 0..<100 where tour.stop?.number != 2 { try? await Task.sleep(nanoseconds: 10_000_000) }
        keeper.apps.onEvent(.opened, "com.example.One"); equal(tasks, 0)
        for _ in 0..<300 where tour.stop != nil { try? await Task.sleep(nanoseconds: 10_000_000) }
        equal(stops, ["1/3 One", "2/3 Two", "3/3 Three"], "and only once"); equal(tour.report, Tour.Report(done: 3))
        keeper.apps.onEvent(.opened, "com.example.One"); equal(tasks, 1)
    }
    await test("it stops after the program it is with") {
        let keeper = AppsKeeper(), tour = Tour(keeper, WindowKeeper())
        tour.end(); expect(!tour.isEnding, "there is nothing to stop")
        let walk = Task { await tour.go(list) { .init() } }
        for _ in 0..<100 where tour.stop == nil { try? await Task.sleep(nanoseconds: 5_000_000) }
        tour.end(); expect(tour.isEnding)
        await walk.value
        equal(tour.report, Tour.Report(done: 1)); expect(tour.stop == nil && !tour.isEnding)
        await tour.go([]) { .init() }; equal(tour.report, Tour.Report(done: 1))
    }
}
