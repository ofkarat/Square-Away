// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit

private let mac = Display(id: "mac", name: "Built-in Retina Display", isOwn: true, isBuiltIn: true, area: WorkArea(frame: CGRect(x: 0, y: 0, width: 1512, height: 982), free: CGRect(x: 0, y: 33, width: 1512, height: 869)))
private let tv = Display(id: "tv", name: "TV", isOwn: false, isBuiltIn: false, area: WorkArea(frame: CGRect(x: 1512, y: 0, width: 1920, height: 1080), free: CGRect(x: 1512, y: 25, width: 1920, height: 1055)))
private let desk = Display(id: "desk", name: "Studio", isOwn: false, isBuiltIn: false, area: WorkArea(frame: CGRect(x: -2560, y: -200, width: 2560, height: 1440), free: CGRect(x: -2560, y: -175, width: 2560, height: 1415)))

private func window(_ id: CGWindowID, _ pid: pid_t, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> ScreenWindow { ScreenWindow(id: id, pid: pid, frame: CGRect(x: x, y: y, width: width, height: height)) }

@MainActor func displayTests() async {
    await test("which display is meant: the one of the Mac, the connected one, or one of several") {
        equal(DisplayTarget.own.find([mac, tv])?.id, "mac"); equal(DisplayTarget.connected.find([mac, tv, desk])?.id, "tv"); expect(DisplayTarget.connected.find([mac]) == nil)
        equal(DisplayTarget.named(id: "desk", name: "Studio").find([mac, tv, desk])?.id, "desk"); expect(DisplayTarget.named(id: "desk", name: "Studio").find([mac, tv]) == nil)
        equal(DisplayTarget.named(id: "another port", name: "TV").find([mac, tv])?.id, "tv", "the same display after it was plugged in somewhere else")
        equal(DisplayTarget.choices([mac]), [.own, .connected]); equal(DisplayTarget.choices([mac, tv]), [.own, .connected])
        equal(DisplayTarget.choices([mac, tv, desk]), [.own, .connected, .named(id: "tv", name: "TV"), .named(id: "desk", name: "Studio")])
        equal(DisplayTarget.choices([mac], with: .named(id: "tv", name: "TV")).last, .named(id: "tv", name: "TV"), "a chosen one stays while it is away")
        for target in [DisplayTarget.own, .connected, .named(id: "tv", name: "TV")] { equal(try JSONDecoder().decode(DisplayTarget.self, from: JSONEncoder().encode(target)), target) }
        equal(Display.next(after: "mac", [mac, tv])?.id, "tv"); equal(Display.next(after: "tv", [mac, tv])?.id, "mac"); equal(Display.next(after: "tv", [mac, tv, desk])?.id, "desk"); expect(Display.next(after: "mac", [mac]) == nil)
        expect(!tv.isOutOfReach && desk.isOutOfReach)
    }
    await test("the displays of this Mac: one of them is its own, and each has a number that stays") {
        let all = Display.all()
        equal(all.filter(\.isOwn).count, 1); equal(Set(all.map(\.id)).count, all.count); equal(all.map(\.area), WorkArea.all()); equal(all.map(\.id), Display.all().map(\.id))
        expect(all.allSatisfy { !$0.name.isEmpty })
    }
    await test("a window on another display: over all of it, in the middle, or as it is") {
        let chat = window(1, 1, 100, 133, 800, 600), size = WindowLayout.Size(width: 0.5, height: 0.5)
        func goal(_ arrival: Arrival, _ window: ScreenWindow = chat) -> WindowGoal { arrival.goal(window, from: mac.area.free, to: tv.area.free, size: size, gap: 8) }
        equal(goal(.fill).place, CGRect(x: 1520, y: 33, width: 1904, height: 1039)); equal(goal(.fill).origin(for: CGSize(width: 904, height: 539)), CGPoint(x: 2020, y: 283), "one that keeps its size stands in the middle")
        let middle = goal(.center).place
        expect(abs(middle.midX - tv.area.free.midX) <= 1 && abs(middle.midY - tv.area.free.midY) <= 1); equal(middle.width, 952)
        let same = goal(.same)
        equal(same.place.size, chat.frame.size); expect(tv.area.free.contains(same.place)); equal(same.place.minX, 1512 + (1120 * 100 / 712 as CGFloat).rounded()); equal(same.place.minY, 25 + (455 * 100 / 269 as CGFloat).rounded())
        // As large as the display it comes from, and larger than the one it goes to.
        equal(goal(.same, window(2, 1, 0, 33, 1512, 869)).place, CGRect(x: 1716, y: 118, width: 1512, height: 869))
        equal(Arrival.same.goal(window(3, 1, 1512, 25, 1920, 1055), from: tv.area.free, to: mac.area.free, size: size, gap: 8).place, mac.area.free)
    }
    await test("which windows go: those of some programs, a single one, or all of a display") {
        let one = window(7, 1, 0, 33, 500, 500)
        expect(WindowKeeper.Load.programs(["a"]).includes(one, "a", on: "tv")); expect(!WindowKeeper.Load.programs(["a"]).includes(one, "b", on: "tv")); expect(!WindowKeeper.Load.programs(["a"], from: "mac").includes(one, "a", on: "tv"))
        expect(WindowKeeper.Load.everything(from: "tv").includes(one, "b", on: "tv")); expect(!WindowKeeper.Load.everything(from: "mac").includes(one, "b", on: "tv")); expect(!WindowKeeper.Load.everything(from: "tv").includes(one, AppsKeeper.own, on: "tv"), "the button stays under the pointer"); expect(WindowKeeper.Load.window(7).includes(one, "b", on: "tv")); expect(!WindowKeeper.Load.window(8).includes(one, "b", on: "tv"))
    }
    await test("programs with a display of their own are arranged there, if it is connected and nobody has said not to touch them") {
        let options = WindowKeeper.Options(untouched: ["film"], homes: ["chat": .connected, "film": .connected, "mail": .own])
        equal(options.display("chat", now: 0, [mac, tv]), 1); equal(options.display("chat", now: 0, [mac]), 0); equal(options.display("film", now: 0, [mac, tv]), 0); equal(options.display("mail", now: 1, [mac, tv]), 0); equal(options.display("notes", now: 1, [mac, tv]), 1)
    }
    await test("the programs on a display: by their names, each one once, with the number of its windows") {
        typealias Window = WindowKeeper.Scene.Window
        let scene = WindowKeeper.Scene(displays: [mac, tv], windows: [Window(app: "z", frame: .zero, display: 0), Window(app: "b", frame: .zero, display: 0), Window(app: "z", frame: .zero, display: 0, isWhole: true), Window(app: "z", frame: .zero, display: 1), Window(app: AppsKeeper.own, frame: .zero, display: 0)])
        let here = scene.programs(on: "mac") { $0.uppercased() }
        equal(here.map(\.name), ["B", "Z"]); equal(here.map(\.count), [1, 2]); equal(here.map(\.isWhole), [false, true]); equal(scene.programs(on: "tv") { $0 }.map(\.count), [1]); equal(scene.programs(on: "desk") { $0 }, [])
    }
    await test("with one display there is nowhere to go, and nothing breaks") {
        guard Display.all().count == 1 else { return }
        let name = "com.ofkarat.squareaway.tests.displays", defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name); Loc.apply(.system) }
        let keeper = Housekeeper(settings: Settings(defaults: defaults), defaults: defaults)
        Loc.apply(.en)
        keeper.moveFront(); equal(keeper.notices.notice?.text, L("There is only one display")); keeper.notices.hide()
        keeper.swapDisplays(); equal(keeper.notices.notice?.text, L("There is only one display"))
        equal(await keeper.windows.send([(.everything(from: mac.id), .connected)], as: .fill, .init()), .init())
        keeper.setHome([AppRef(id: "a", name: "A"), AppRef(id: "b", name: "B")], .connected); keeper.setHome([AppRef(id: "a", name: "A")], .own)
        equal(keeper.settings.homes.map(\.display), [.own, .connected]); keeper.setHome([AppRef(id: "a", name: "A")], nil); equal(keeper.settings.homes.map(\.id), ["b"])
        await keeper.displaysChanged()
    }
}

@MainActor func filmTests() async {
    let now = Date(), page = window(1, 10, 136, 87, 1240, 767), film = window(1, 10, 0, 0, 1512, 982)
    func click(_ x: CGFloat, _ y: CGFloat, _ window: ScreenWindow = page, _ seconds: TimeInterval = 1) -> Cinema.Click { Cinema.Click(place: CGPoint(x: x, y: y), count: 1, time: now.addingTimeInterval(-seconds), window: window) }
    func found(_ front: [ScreenWindow], _ click: Cinema.Click?, player: pid_t = 99) -> Cinema.Film? { Cinema.film(front, on: mac.area, click: click, now: now) { $0 == player } }

    await test("a film in full screen: only after a click in the page, and only while the browser hides its tools") {
        let good = click(1300, 800)
        equal(found([film], good), Cinema.Film(screen: film, click: good)); equal(found([window(1, 10, 0, 33, 1512, 949)], good)?.window, 1, "below the camera")
        expect(found([film], nil) == nil, "with the keys"); expect(found([film], click(170, 100)) == nil, "the green button"); expect(found([film], click(1300, 800, page, 5)) == nil, "long ago"); expect(found([film], click(1300, 800, window(5, 11, 136, 87, 1240, 767))) == nil, "in another program")
        let bar = window(2, 10, 0, 33, 1512, 78)
        expect(Cinema.film([bar, film], on: mac.area, click: good, now: now, hasTools: true) { _ in false } == nil, "the browser itself, with its address on top"); equal(found([bar, film], good)?.window, 1, "the strip is there, but it is empty"); expect(found([page], good) == nil, "a usual window")
        equal(Cinema.tools(of: film, [bar, film], mac.area), CGPoint(x: 756, y: 93)); expect(Cinema.tools(of: film, [window(2, 10, 0, 33, 1512, 28), film], mac.area) == nil, "a title is no address"); expect(Cinema.tools(of: film, [window(2, 11, 0, 33, 1512, 78), film], mac.area) == nil, "of another program")
        expect(found([window(1, 10, 1512, 0, 1920, 1080)], good) == nil, "it is on the other display already")
        // Safari shows a film in a window of its own, and the page stays where it was.
        let apart = window(8, 10, 0, 0, 1512, 982)
        equal(found([apart], good)?.window, 1); equal(found([apart], good)?.screen, apart); equal(Cinema.film([apart], on: mac.area, click: good, now: now, hasTools: true) { _ in false }?.screen, apart, "whatever the other window has")
    }
    await test("a player needs no click") {
        equal(found([film], nil, player: 10), Cinema.Film(screen: film, click: nil)); expect(found([page], nil, player: 10) == nil)
        expect(Cinema.players.contains("com.apple.QuickTimePlayerX") && Cinema.players.isDisjoint(with: Browsers.all().map(\.id)))
    }
    await test("the same spot of the window on the other display") {
        equal(click(1300, 800).place(in: CGRect(x: 1800, y: 200, width: 1240, height: 767)), CGPoint(x: 2964, y: 913)); expect(click(1300, 800).place(in: CGRect(x: 1800, y: 200, width: 1100, height: 767)) == nil, "something else may be there")
    }
}
