// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit
import SwiftUI

@MainActor func layoutTests() async {
    let area = CGRect(x: 0, y: 33, width: 1512, height: 860)

    await test("the windows stay on the display and do not cover each other") {
        for layout in WindowLayout.allCases {
            for count in 1...12 {
                for gap in WindowLayout.gaps.compactMap({ $0 }) {
                    let frames = layout.frames(count, in: area, size: .init(), gap: gap)
                    equal(frames.count, count)
                    expect(frames.allSatisfy(area.contains), "\(layout) \(count)")
                    // As many as there are places; the others lie on them in turn.
                    let places = [WindowLayout.columns, .grid].contains(layout) ? count : [.leftRight, .rightLeft, .topBottom, .bottomTop].contains(layout) ? 2 : layout == .corners ? 4 : 1
                    let first = frames.prefix(places)
                    for (index, frame) in first.enumerated() { expect(!first.dropFirst(index + 1).contains { !$0.intersection(frame).isEmpty }, "\(layout) \(count): one over the other") }
                }
            }
        }
        equal(Set(WindowLayout.same + WindowLayout.shared), Set(WindowLayout.allCases)); equal(WindowLayout.same.count + WindowLayout.shared.count, WindowLayout.allCases.count)
        for layout in WindowLayout.same { equal(Set(layout.frames(5, in: area, size: .init(), gap: 8).map(NSStringFromRect)).count, 1, "one place for all: \(layout)") }
    }
    await test("the middle, the halves, the corners and three columns") {
        func frames(_ layout: WindowLayout, _ count: Int, _ gap: Int = 0) -> [CGRect] { layout.frames(count, in: area, size: .init(width: 0.5, height: 0.5), gap: gap) }
        equal(frames(.center, 2), Array(repeating: CGRect(x: 378, y: 249, width: 756, height: 429), count: 2))
        equal(frames(.fill, 1, 8), [area.insetBy(dx: 8, dy: 8)])
        equal(frames(.columns, 3).map(\.minX), [0, 504, 1008])
        equal(frames(.left, 1, 8), [CGRect(x: 8, y: 41, width: 744, height: 844)]); equal(frames(.right, 1, 8), [CGRect(x: 760, y: 41, width: 744, height: 844)])
        equal(frames(.bottomRight, 1), [CGRect(x: 756, y: 463, width: 756, height: 430)])
        equal(frames(.leftRight, 3).map(\.minX), [0, 756, 0]); equal(frames(.rightLeft, 2).map(\.minX), [756, 0])
        equal(frames(.topBottom, 2).map(\.minY), [33, 463]); equal(frames(.bottomTop, 2).map(\.minY), [463, 33])
        equal(frames(.corners, 4).map(\.origin), [CGPoint(x: 0, y: 33), CGPoint(x: 756, y: 33), CGPoint(x: 0, y: 463), CGPoint(x: 756, y: 463)])
    }
    await test("the places are those of macOS, and it knows them by its own names") {
        // Measured on macOS 27.3 with fn, Control and the arrows; the margins were off.
        let area = CGRect(x: 0, y: 33, width: 1512, height: 869), seen: [(WindowLayout, CGRect, String)] = [
            (.fill, area, "_zoomFill:"), (.left, CGRect(x: 0, y: 33, width: 756, height: 869), "_zoomLeft:"), (.right, CGRect(x: 756, y: 33, width: 756, height: 869), "_zoomRight:"),
            (.top, CGRect(x: 0, y: 33, width: 1512, height: 434), "_zoomTop:"), (.bottom, CGRect(x: 0, y: 467, width: 1512, height: 435), "_zoomBottom:"),
            (.topLeft, CGRect(x: 0, y: 33, width: 756, height: 434), "_zoomTopLeft:"), (.topRight, CGRect(x: 756, y: 33, width: 756, height: 434), "_zoomTopRight:"),
            (.bottomLeft, CGRect(x: 0, y: 467, width: 756, height: 435), "_zoomBottomLeft:"), (.bottomRight, CGRect(x: 756, y: 467, width: 756, height: 435), "_zoomBottomRight:"),
        ]
        for (layout, place, name) in seen {
            equal(layout.frames(1, in: area, size: .init(), gap: 0), [place], "\(layout)"); equal(WindowLayout.single(place, in: area, gap: 0), layout); equal(SystemTiles.command(layout), name)
            equal(WindowLayout.single(layout.frames(1, in: area, size: .init(), gap: 8)[0], in: area, gap: 8), layout); expect(WindowLayout.single(place, in: area, gap: 8) == nil)
        }
        equal(Set(seen.map(\.0)), Set(WindowLayout.same).subtracting([.center])); expect(([.center] + WindowLayout.shared).allSatisfy { SystemTiles.command($0) == nil }); expect([0, 8].contains(SystemTiles.gap))
        // Next to one another it is the same: two columns are "Left" and "Right".
        func names(_ layout: WindowLayout, _ count: Int) -> [WindowLayout?] { layout.frames(count, in: area, size: .init(), gap: 0).map { WindowLayout.single($0, in: area, gap: 0) } }
        equal(names(.leftRight, 3), [.left, .right, .left]); equal(names(.columns, 2), [.left, .right]); equal(names(.corners, 4), [.topLeft, .topRight, .bottomLeft, .bottomRight]); equal(names(.columns, 1), [.fill]); equal(names(.columns, 3), [nil, nil, nil]); equal(names(.center, 1), [nil])
    }
    await test("macOS does it itself only where the space is its own") {
        let mail = ScreenWindow(id: 1, pid: 1, frame: area), left = WindowLayout.left.frames(1, in: area, size: .init(), gap: 0)[0]
        equal(WindowKeeper.Options(isLikeSystem: true, own: ["mail": .left]).goal(mail, "mail", left, in: area), WindowGoal(window: mail, place: left, area: area, hold: Hold(x: .start, y: .middle), command: "_zoomLeft:"))
        expect(WindowKeeper.Options(own: ["mail": .left]).goal(mail, "mail", left, in: area).command == nil); expect(WindowKeeper.Options(isLikeSystem: true).goal(mail, "mail", WindowLayout.center.frames(1, in: area, size: .init(), gap: 0)[0], in: area).command == nil)
        // Next to a narrow window macOS makes the other one wider than a half.
        let goal = WindowGoal(window: mail, place: left, area: area, hold: Hold(x: .start, y: .middle))
        expect(goal.isFilled(by: left) && goal.isFilled(by: CGRect(x: 0, y: 33, width: 1282, height: 860))); expect(!goal.isFilled(by: CGRect(x: 0, y: 33, width: 700, height: 860))); expect(!goal.isFilled(by: CGRect(x: 40, y: 33, width: 900, height: 860)))
    }
    await test("one program after another: windows that share the display take their places in turn") {
        func x(_ layout: WindowLayout, _ turn: Int, _ apps: [String] = ["a"]) -> [CGPoint?] { WindowKeeper.Options(layout: layout, own: ["chat": .right], turn: turn).places(apps, in: area).map { $0?.origin } }
        equal((0..<3).map { x(.leftRight, $0)[0]?.x }, [0, 756, 0]); equal((0..<5).map { x(.grid, $0)[0] }, [CGPoint(x: 0, y: 33), CGPoint(x: 756, y: 33), CGPoint(x: 0, y: 463), CGPoint(x: 756, y: 463), CGPoint(x: 0, y: 33)])
        equal(x(.columns, 3)[0]?.x, 1134, "four of them, however many programs there are"); equal(x(.leftRight, 1, ["chat"])[0]?.x, 756, "a place of its own"); equal(x(.leftRight, 1, ["a", "a"]).map { $0?.x }, [756, 0], "a program with two windows")
        equal(WindowKeeper.Options(turn: 7).places(["a"], in: area), WindowKeeper.Options().places(["a"], in: area))
    }
    await test("programs with a place of their own, and those that are left alone") {
        let options = WindowKeeper.Options(layout: .leftRight, gap: 0, own: ["chat": .topRight], untouched: ["film"])
        let places = options.places(["notes", "chat", "film", "mail"], in: area)
        equal(places.map { $0?.origin }, [CGPoint(x: 0, y: 33), CGPoint(x: 756, y: 33), nil, CGPoint(x: 756, y: 33)])
        equal(places[1]?.height, 430); equal(places[3]?.height, 860, "the others share the display as if those were not there")
        equal(options.hold("chat", places[1] ?? .zero, in: area), Hold(x: .end, y: .start)); equal(options.hold("mail", places[3] ?? .zero, in: area), Hold(x: .end, y: .middle)); equal(WindowKeeper.Options(own: ["chat": .left]).hold("mail", .zero, in: area), .middle)
    }
    await test("a window that never changes its size stands where macOS puts it with its own keys") {
        // Measured on macOS 27.3 with fn, Control and the arrows: how far from the left and from the top.
        let area = CGRect(x: 0, y: 33, width: 1512, height: 869), layouts: [WindowLayout] = [.top, .bottom, .left, .right, .topLeft, .topRight, .bottomLeft, .bottomRight, .fill]
        let seen: [(CGSize, [[CGFloat]])] = [
            (CGSize(width: 230, height: 408), [[641, 0], [641, 461], [0, 231], [1282, 231], [0, 0], [1282, 0], [0, 461], [1282, 461], [641, 231]]),
            (CGSize(width: 326, height: 720), [[593, 0], [593, 149], [0, 75], [1186, 75], [0, 0], [1186, 0], [0, 149], [1186, 149], [593, 75]]),
            (CGSize(width: 1226, height: 553), [[143, 0], [143, 316], [0, 158], [286, 158], [0, 0], [286, 0], [0, 316], [286, 316], [143, 158]]),
            // Higher than the free area: it hangs over the lower edge and never over the upper one.
            (CGSize(width: 900, height: 940), [[306, 0], [306, 0], [0, 0], [612, 0], [0, 0], [612, 0], [0, 0], [612, 0], [306, 0]]),
        ]
        for (size, places) in seen {
            for (layout, place) in zip(layouts, places) {
                for gap in WindowLayout.gaps.compactMap({ $0 }) {
                    let frame = layout.frames(1, in: area, size: .init(), gap: gap)[0], hold = layout.hold(frame, in: area, gap: gap)
                    let start = WindowGoal(window: ScreenWindow(id: 1, pid: 1, frame: .zero), place: frame, area: area, hold: hold).origin(for: size), far = CGFloat(gap)
                    // With a space between the windows it keeps as far from the edges as the others.
                    let x = hold.x == .start ? place[0] + far : hold.x == .end ? place[0] - far : place[0], y = size.height > 869 - 2 * far ? nil : 33 + (hold.y == .start ? place[1] + far : hold.y == .end ? place[1] - far : place[1])
                    equal(start.x, x, "\(layout), \(size), \(gap)")
                    if let y { equal(start.y, y, "\(layout), \(size), \(gap)") } else { equal(start.y, 33, "\(layout)") }
                }
            }
        }
        // Next to one another: at its own edge, and one between two others in the middle of its place.
        let thirds = WindowLayout.columns.frames(3, in: area, size: .init(), gap: 0)
        equal(thirds.map { WindowLayout.columns.hold($0, in: area, gap: 0) }, [Hold(x: .start, y: .middle), .middle, Hold(x: .end, y: .middle)])
        equal(WindowLayout.cascade.hold(thirds[1], in: area, gap: 0), .corner, "every title bar is to be seen")
        // The same on a display to the left of the Mac's.
        let left = CGRect(x: -1920, y: 25, width: 1920, height: 1055), place = WindowLayout.right.frames(1, in: left, size: .init(), gap: 0)[0]
        equal(WindowGoal(window: ScreenWindow(id: 1, pid: 1, frame: .zero), place: place, area: left, hold: WindowLayout.right.hold(place, in: left, gap: 0)).origin(for: CGSize(width: 300, height: 655)), CGPoint(x: -300, y: 225))
    }
    await test("a saved layout finds its windows by title and then by order") {
        func record(_ app: String, _ title: String) -> WindowRecord { WindowRecord(app: app, title: title, number: 0, frame: area, area: area) }
        let layout = SavedLayout(name: "", date: Date(), displays: [], windows: [record("a", "one"), record("a", "two"), record("b", "three")])
        equal(layout.match([("a", "two"), ("a", "new"), ("c", "one"), ("b", "")]), [1, 0, nil, 2])
        equal(layout.match([]), [])
    }
    await test("on the same display a window comes back exactly, on another one everything keeps its share") {
        let window = WindowRecord(app: "a", title: "", number: 0, frame: CGRect(x: 100, y: 100, width: 800, height: 600), area: area)
        let layout = SavedLayout(name: "", date: Date(), displays: [CGRect(x: 0, y: 0, width: 1512, height: 982)], windows: [window])
        equal(layout.frame(of: window, on: [WorkArea(frame: layout.displays[0], free: area.insetBy(dx: 0, dy: 3))]), window.frame, "only the Dock is higher now")
        equal(layout.frame(of: window, on: [WorkArea(frame: CGRect(x: 0, y: 0, width: 3024, height: 1964), free: CGRect(x: 0, y: 33, width: 3024, height: 1720))]), CGRect(x: 200, y: 167, width: 1600, height: 1200))
    }
    await test("the middle is where macOS centers a window, however high the Dock is, and a window with a size of its own stands there too") {
        for real in stride(from: CGFloat(48), through: 96, by: 0.3) {
            // macOS tells whole points and counts with the rest.
            let screen: CGFloat = 982, top: CGFloat = 33
            func macOS(_ height: CGFloat) -> CGFloat { screen - (real + (screen - top - real - height) / 2).rounded(.down) - height }
            let room = CGRect(x: 0, y: top, width: 1512, height: screen - top - real.rounded(.up))
            for share in stride(from: 0.3, through: 0.98, by: 0.04) {
                let place = WindowLayout.center.frames(1, in: room, size: .init(width: 0.6, height: share), gap: 0)[0]
                equal(place.minY, macOS(place.height), "\(real), \(share)")
                expect(abs(place.height - room.height * share) <= 1.5)
                guard real.truncatingRemainder(dividingBy: 1) > 0.05 else { continue }
                for height in [CGFloat(401), 640, 743] { equal(WindowGoal(window: ScreenWindow(id: 1, pid: 1, frame: room), place: place, area: room, hold: .middle).origin(for: CGSize(width: 700, height: height)).y, macOS(height), "\(real), \(height)") }
            }
        }
    }
    await test("windows in full screen are known by their places") {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982), usual = WorkArea(frame: screen, free: CGRect(x: 0, y: 33, width: 1512, height: 875)), bare = WorkArea(frame: screen, free: CGRect(x: 0, y: 33, width: 1512, height: 949))
        func window(_ id: CGWindowID, _ pid: pid_t, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> ScreenWindow { ScreenWindow(id: id, pid: pid, frame: CGRect(x: x, y: y, width: width, height: height)) }
        let browser = window(1, 10, 0, 155, 1512, 827), tools = window(2, 10, 0, 33, 1512, 158), hidden = window(13, 10, 0, -700, 1512, 600), mail = window(3, 20, 0, 33, 1512, 949), title = window(4, 20, 0, 33, 1512, 32), notes = window(5, 30, 136, 87, 1240, 767)
        for area in [usual, bare] {
            let found = FullScreen([browser, tools, mail, title, notes], front: [notes], [area])
            equal(found.windows, [browser, mail]); equal(found.fixed, [1, 2, 3, 4])
            // Its own desktop is in front.
            equal(FullScreen([browser, tools, hidden, notes], front: [browser, tools, hidden], [area]).windows, [browser])
        }
        // Usual windows, however large: over the whole free area, down behind the Dock, and as a tool with a narrow window above it.
        for area in [usual, bare] {
            equal(FullScreen([window(6, 40, 0, 33, 1512, area.free.height), window(7, 40, 200, 400, 900, 582), window(8, 50, 0, 33, 1512, 40), notes], front: [notes], [area]).fixed, [])
        }
        // A game that covers the desktop: other windows are to be seen beside it, so it has no desktop of its own, and it is not arranged either.
        let game = window(9, 60, 0, 0, 1512, 982), covered = FullScreen([game, notes], front: [game, notes], [usual])
        equal(covered.windows, []); equal(covered.fixed, [9])
        // Two side by side, and a second display with windows of its own.
        let left = window(10, 70, 0, 33, 754, 949), right = window(11, 80, 758, 33, 754, 949), side = WorkArea(frame: CGRect(x: 1512, y: 0, width: 1920, height: 1080), free: CGRect(x: 1512, y: 25, width: 1920, height: 1055)), other = window(12, 90, 1600, 100, 800, 600)
        equal(FullScreen([left, right, other], front: [left, right, other], [usual, side]).windows, [left, right])
        equal(FullScreen([browser], front: [], []).windows, [])
    }
}

@MainActor func windowTests() async {
    let main = WindowPlace.Display(frame: CGRect(x: 0, y: 0, width: 1512, height: 982), visible: CGRect(x: 0, y: 82, width: 1512, height: 867))
    let side = WindowPlace.Display(frame: CGRect(x: 1512, y: 0, width: 1920, height: 1080), visible: CGRect(x: 1512, y: 0, width: 1920, height: 1055))
    let size = CGSize(width: 900, height: 660)

    await test("our own window: first in the middle, later where it was left, always as a whole on a display") {
        equal(WindowPlace.frame(saved: nil, size: size, displays: [main], main: main), CGRect(x: 306, y: 186, width: 900, height: 660))
        let left = CGRect(x: 1700, y: 200, width: 900, height: 660)
        equal(WindowPlace.frame(saved: left, size: size, displays: [main, side], main: main), left)
        let alone = WindowPlace.frame(saved: left, size: size, displays: [main], main: main)
        expect(main.visible.contains(alone), "the other display is gone: \(alone)")
        expect(main.visible.contains(WindowPlace.frame(saved: CGRect(x: 100, y: -300, width: 900, height: 660), size: size, displays: [main], main: main)), "never behind the Dock")
    }
    await test("our own window at a place too small for it: where it belongs in it, and always as a whole on the display") {
        func isRight(_ side: Hold.Side, _ frame: (first: CGFloat, last: CGFloat), _ place: (first: CGFloat, last: CGFloat), _ area: (first: CGFloat, last: CGFloat)) -> Bool {
            // To be there as a whole comes first.
            if frame.first == area.first || frame.last == area.last { return true }
            return side == .start ? frame.first == place.first : side == .end ? frame.last == place.last : abs(frame.first + frame.last - place.first - place.last) <= 1
        }
        for size in [CGSize(width: 1512, height: 860), CGSize(width: 1100, height: 620), CGSize(width: 700, height: 420)] {
            let area = CGRect(origin: CGPoint(x: 0, y: 33), size: size)
            for layout in WindowLayout.allCases {
                for count in 1...4 {
                    for place in layout.frames(count, in: area, size: .init(width: 0.3, height: 0.3), gap: 8) {
                        let hold = layout.hold(place, in: area, gap: 8), goal = WindowGoal(window: ScreenWindow(id: 1, pid: 1, frame: area), place: place, area: area, hold: hold), frame = goal.frame(atLeast: Metrics.smallest, in: area)
                        expect(area.contains(frame), "\(layout): \(frame)")
                        equal(frame.size, CGSize(width: max(place.width, 684), height: max(place.height, 400)), "\(layout)")
                        expect(isRight(hold.x, (frame.minX, frame.maxX), (place.minX, place.maxX), (area.minX, area.maxX)), "\(layout): \(frame) in \(place)")
                        expect(isRight(hold.y, (frame.minY, frame.maxY), (place.minY, place.maxY), (area.minY, area.maxY)), "\(layout): \(frame) in \(place)")
                    }
                }
            }
        }
    }
}

/// The real window with everything in it, but nobody sees it: it is as good as transparent and does not come to the front.
@MainActor private final class OwnWindow {
    let window: NSWindow, settings: Settings, keeper: Housekeeper, navigation = Navigation()
    private static let name = "com.ofkarat.squareaway.tests.window"

    init() {
        NSApplication.shared.setActivationPolicy(.accessory)
        let defaults = UserDefaults(suiteName: Self.name)!
        defaults.removePersistentDomain(forName: Self.name)
        settings = Settings(defaults: defaults)
        keeper = Housekeeper(settings: settings, defaults: defaults)
        window = WindowFactory.main(MainView(settings: settings, navigation: navigation, updates: UpdateController(defaults: defaults, current: Version("3.4")!, installer: nil), keeper: keeper))
        window.alphaValue = 0.01
        window.ignoresMouseEvents = true
        // Whoever sits at the Mac may be looking at a program in full screen meanwhile.
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        keeper.windows.own = { [window] in window.isVisible ? window : nil }
    }

    func close() {
        window.close()
        window.contentViewController = nil
        settings.language = .system
        UserDefaults.standard.removePersistentDomain(forName: Self.name)
    }

    /// Where it stands, counted from the upper left corner as in the layouts.
    var place: CGRect {
        let frame = window.frame
        return CGRect(x: frame.minX, y: NSScreen.screens[0].frame.maxY - frame.maxY, width: frame.width, height: frame.height)
    }
}

@MainActor func ownWindowTests() async {
    guard !NSScreen.screens.isEmpty else { return expect(false, "no display") }
    let own = OwnWindow(), window = own.window
    defer { own.close() }

    await test("our own window never gets smaller than 684 × 400: before it is shown, after it, on every page and in every direction of writing") {
        @MainActor func squeeze(_ what: String) async {
            window.setFrame(CGRect(origin: window.frame.origin, size: CGSize(width: 300, height: 200)), display: true)
            _ = await until { window.frame.size == Metrics.smallest }
            equal(window.frame.size, CGSize(width: 684, height: 400), what)
        }
        equal(window.frame.size, Metrics.window)
        await squeeze("not shown yet")
        window.orderFront(nil)
        await squeeze("shown")
        for language in [AppLanguage.de, .ar, .en] {
            own.settings.language = language
            WindowFactory.turn(window)
            for page in Page.allCases {
                own.navigation.page = page
                try await Task.sleep(nanoseconds: 30_000_000)
                await squeeze("\(page), \(language.rawValue)")
            }
        }
        // Whoever asks for less gets the smallest size, and more is still possible.
        window.minSize = .zero; window.contentMinSize = .zero
        await squeeze("without limits")
        window.setFrame(CGRect(origin: window.frame.origin, size: CGSize(width: 900, height: 600)), display: true)
        equal(window.frame.size, CGSize(width: 900, height: 600))
    }
    await test("the panel stands under its sign and as a whole on the screen, and the window around it never changes") {
        let screen = CGRect(x: 0, y: 70, width: 1512, height: 888)
        for x in stride(from: CGFloat(0), through: 1512, by: 84) {
            let frame = PanelPlace.frame(CGSize(width: Metrics.panel, height: 600), under: CGRect(x: x, y: 958, width: 30, height: 24), on: screen)
            expect(screen.contains(frame), "\(x): \(frame)"); expect(frame.maxY < 958)
        }
        let sign = CGRect(x: 700, y: 958, width: 30, height: 24), room = PanelPlace.room(under: sign, on: screen)
        let faces = [180, 420, room].map { PanelPlace.frame(CGSize(width: Metrics.panel, height: $0), under: sign, on: screen) }, windows = faces.map { PanelPlace.window(around: $0, on: screen) }
        for (window, face) in zip(windows, faces) { equal(window, windows[0]); expect(window.contains(face) && screen.contains(face)); equal(window.midX, face.midX) }
        equal(faces.last?.height, room, "the highest panel is as high as the room under the sign")
    }
    await test("a size saved by an older version is raised to the smallest one") {
        let name = "com.ofkarat.squareaway.tests.places", defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(NSStringFromRect(CGRect(x: 200, y: 500, width: 684, height: 66)), forKey: "window")
        WindowPlaces(defaults: defaults).place(window)
        equal(window.frame.size, Metrics.smallest); equal(window.frame.maxY, 566, "the upper edge stays"); expect(window.screen?.visibleFrame.contains(window.frame) == true)
    }
    await test("our own window takes its place in all 18 layouts and goes back") {
        guard let area = WorkArea.all().first?.free else { return expect(false, "no display") }
        equal(WindowLayout.allCases.count, 18)
        window.setFrame(CGRect(origin: CGPoint(x: 120, y: 160), size: CGSize(width: 820, height: 560)), display: true)
        let before = window.frame, windows = own.keeper.windows
        for layout in WindowLayout.allCases {
            var options = WindowKeeper.Options(layout: layout, gap: 8)
            equal(await windows.arrange(options), .init(done: 1), "\(layout)")
            let place = layout.frames(1, in: area, size: .init(), gap: 8)[0], size = CGSize(width: max(684, place.width), height: max(400, place.height))
            equal(own.place, WindowGoal(window: ScreenWindow(id: 0, pid: 0, frame: place), place: place, area: area, hold: layout.hold(place, in: area, gap: 8)).frame(atLeast: Metrics.smallest, in: area), "\(layout)")
            equal(own.place.size, size, "\(layout)"); expect(area.contains(own.place))
            expect(windows.canUndo); equal(await windows.undo(), .init(done: 1)); equal(window.frame, before, "back from \(layout)")
            // A place of its own counts more than the common one.
            options.own = [AppsKeeper.own: .right]
            _ = await windows.arrange(options)
            equal(own.place.maxX, area.maxX - 8); _ = await windows.undo()
        }
        equal(await windows.arrange(.init(layout: .fill, untouched: [AppsKeeper.own])), .init(), "left alone"); equal(window.frame, before)
        for _ in 0..<3 { _ = await windows.arrange(.init(layout: .left)) }
        _ = await windows.undo(); equal(window.frame, before, "the way back does not get lost when the button is pressed again")
    }
    await test("a remembered layout brings our own window back, and in the picture it is there too") {
        let windows = own.keeper.windows, before = window.frame, layout = await windows.remember("Work")
        equal(layout.windows.filter { $0.app == AppsKeeper.own }.map(\.frame), [own.place])
        window.setFrame(CGRect(origin: CGPoint(x: 40, y: 200), size: CGSize(width: 700, height: 420)), display: true)
        equal(await windows.restore(layout), .init(done: 1)); equal(window.frame, before)
        await windows.look()
        equal(windows.scene.windows.filter { $0.app == AppsKeeper.own }.map(\.frame), [own.place])
        window.orderOut(nil)
        _ = await until { !ScreenWindow.all().contains { $0.id == CGWindowID(window.windowNumber) } }
        equal(await windows.arrange(.init(layout: .fill)), .init(), "a closed one is nobody's business"); equal(window.frame, before)
    }
    await test("Square Away is not among the programs anywhere else") {
        let apps = own.keeper.apps
        expect(!apps.open.contains(AppsKeeper.own) && !apps.order.contains(AppsKeeper.own) && !apps.targets(.closeOthers, []).contains { $0.id == AppsKeeper.own })
        expect(!AppsKeeper.find().contains { $0.id == AppsKeeper.own }, "neither to choose nor to uninstall")
    }
}

/// A display with windows, and a shortcut that moves them like the real one.
private final class Desk {
    var windows: [ScreenWindow]
    var smallest: [CGWindowID: CGSize] = [:], largest: [CGWindowID: CGSize] = [:]
    /// Windows that never move.
    var stuck: Set<CGWindowID> = []
    /// Near an edge a window does not grow over it. Whether it may hang over it when it is moved, nobody has promised.
    var staysInside = false
    let screen = CGRect(x: 0, y: 33, width: 1512, height: 872)
    /// Another display. Until the steps are over macOS takes a window for one of the display it comes from.
    var other = CGRect.zero
    var runs = 0
    var isGone = false
    /// Somebody clicks a window while the steps are on their way.
    var click: CGWindowID?

    init(_ frames: [CGRect]) { windows = frames.enumerated().map { ScreenWindow(id: CGWindowID($0 + 1), pid: 1, frame: $1) } }

    /// Fractions with a comma, as in half of the languages.
    private func number(_ value: CGFloat) -> String { value == value.rounded() ? String(Int(value)) : String(Double(value)).replacingOccurrences(of: ".", with: ",") }
    private func line(_ window: ScreenWindow) -> String {
        let frame = window.frame
        return [frame.minX, frame.minY, frame.width, frame.height].map(number).joined(separator: "|")
    }

    func run(_ steps: [WindowShortcut.Step]) -> [String]? {
        guard !isGone else { return nil }
        runs += 1
        if runs == 2, let click, let index = windows.firstIndex(where: { $0.id == click }) { windows.insert(windows.remove(at: index), at: 0) }
        let homes = Dictionary(uniqueKeysWithValues: windows.map { ($0.id, other.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) ? other : screen) })
        for step in steps {
            guard windows.indices.contains(step.n - 1), line(windows[step.n - 1]) == step.at, !stuck.contains(windows[step.n - 1].id) else { continue }
            let old = windows[step.n - 1], screen = homes[old.id] ?? screen, least = smallest[old.id] ?? .zero, most = largest[old.id] ?? screen.size
            var frame = old.frame
            if step.what == .move {
                frame.origin = CGPoint(x: step.x, y: step.y)
                if staysInside { frame.origin = CGPoint(x: min(frame.minX, max(0, screen.maxX - frame.width)), y: min(frame.minY, max(33, screen.maxY - frame.height))) }
            } else {
                frame.size = CGSize(width: max(least.width, min(CGFloat(step.w), most.width, screen.maxX - frame.minX)), height: max(least.height, min(CGFloat(step.h), most.height, screen.maxY - frame.minY)))
            }
            windows[step.n - 1] = ScreenWindow(id: old.id, pid: old.pid, frame: frame)
        }
        return windows.map(line)
    }

    var mover: ShortcutMover { ShortcutMover(windows: { self.windows }, run: run, rest: { _ in }) }
    func frame(_ id: CGWindowID) -> CGRect? { windows.first { $0.id == id }?.frame }
}

@MainActor func shortcutTests() async {
    let area = CGRect(x: 0, y: 33, width: 1512, height: 872)
    func goals(_ desk: Desk, _ layout: WindowLayout) -> [WindowGoal] {
        let places = layout.frames(desk.windows.count, in: area, size: .init(), gap: 8)
        return zip(desk.windows, places).map { WindowGoal(window: $0, place: $1, area: area, hold: layout.hold($1, in: area, gap: 8)) }
    }

    await test("many windows go to their places with two questions") {
        let desk = Desk((0..<9).map { (index: Int) -> CGRect in CGRect(x: 40 * index + 100, y: 30 * index + 90, width: 700, height: 500) }), goals = goals(desk, .grid)
        equal(desk.mover.move(goals)?.count, 9); equal(desk.runs, 2)
        for goal in goals { equal(desk.frame(goal.window.id), goal.place) }
    }
    await test("windows at the edges and windows as large as the display") {
        for staysInside in [false, true] {
            for layout in [WindowLayout.leftRight, .corners, .center, .grid, .bottomTop] {
                let desk = Desk([CGRect(x: 900, y: 500, width: 400, height: 300), CGRect(x: 0, y: 33, width: 1512, height: 872), CGRect(x: 1300, y: 700, width: 600, height: 400), CGRect(x: 100, y: 600, width: 1400, height: 300)]), goals = goals(desk, layout)
                desk.staysInside = staysInside
                equal(desk.mover.move(goals)?.count, 4)
                for goal in goals { equal(desk.frame(goal.window.id), goal.place, "\(layout)") }
                expect(desk.runs < 7, "\(desk.runs)")
            }
        }
    }
    await test("windows at one and the same place, and places between the points") {
        let desk = Desk([CGRect(x: 0, y: 33, width: 700, height: 500), CGRect(x: 0, y: 33, width: 700, height: 500), CGRect(x: 10.5, y: 40.5, width: 700.5, height: 500)]), goals = goals(desk, .columns)
        equal(desk.mover.move(goals)?.count, 3)
        for goal in goals { equal(desk.frame(goal.window.id), goal.place) }
    }
    await test("a window that cannot be so small stands in the middle, or at its edge") {
        let desk = Desk([CGRect(x: 100, y: 100, width: 1400, height: 860)])
        desk.smallest[1] = CGSize(width: 1300, height: 800)
        equal(desk.mover.move([WindowGoal(window: desk.windows[0], place: CGRect(x: 356, y: 169, width: 800, height: 600), area: area, hold: .middle)]), [1])
        equal(desk.frame(1), CGRect(x: 106, y: 69, width: 1300, height: 800))
        equal(desk.mover.move([WindowGoal(window: desk.windows[0], place: CGRect(x: 0, y: 33, width: 756, height: 872))]), [1]); equal(desk.frame(1)?.origin, CGPoint(x: 0, y: 33))
    }
    await test("a window that keeps its size gets its place all the same, and it is not asked for another size for long") {
        let size = CGSize(width: 230, height: 408)
        for (layout, place) in [(WindowLayout.top, CGPoint(x: 641, y: 41)), (.right, CGPoint(x: 1274, y: 265)), (.bottomLeft, CGPoint(x: 8, y: 489)), (.fill, CGPoint(x: 641, y: 265))] {
            for staysInside in [false, true] {
                let desk = Desk([CGRect(origin: CGPoint(x: 300, y: 200), size: size)])
                (desk.largest[1], desk.smallest[1], desk.staysInside) = (size, size, staysInside)
                equal(desk.mover.move(goals(desk, layout)), [1]); equal(desk.frame(1), CGRect(origin: place, size: size), "\(layout)"); expect(desk.runs <= 5, "\(layout): \(desk.runs)")
            }
        }
    }
    await test("a window goes to a larger display and has its size there, although macOS cuts it at the borders of the old one") {
        let there = CGRect(x: 1512, y: 30, width: 2560, height: 1410)
        for layout in [WindowLayout.fill, .left, .bottomRight, .center] {
            let desk = Desk([CGRect(x: 200, y: 100, width: 900, height: 600), CGRect(x: 700, y: 300, width: 230, height: 408)])
            (desk.other, desk.largest[2], desk.smallest[2]) = (there, CGSize(width: 230, height: 408), CGSize(width: 230, height: 408))
            let goals = desk.windows.map { window -> WindowGoal in
                let place = layout.frames(1, in: there, size: .init(), gap: 0)[0]
                return WindowGoal(window: window, place: place, area: there, hold: layout.hold(place, in: there, gap: 0))
            }
            expect(goals.allSatisfy(\.isAbroad)); equal(desk.mover.move(goals), [1, 2]); equal(desk.frame(1), goals[0].place, "\(layout)")
            equal(desk.frame(2), CGRect(origin: goals[1].origin(for: CGSize(width: 230, height: 408)), size: CGSize(width: 230, height: 408)), "\(layout)"); expect(desk.runs < 7, "\(desk.runs)")
        }
    }
    await test("somebody clicks a window meanwhile: no other one is taken for it") {
        let desk = Desk((0..<4).map { (index: Int) -> CGRect in CGRect(x: 60 * index, y: 40 + 50 * index, width: 600 + 10 * index, height: 400) }), goals = goals(desk, .corners)
        desk.click = 4
        equal(desk.mover.move(goals)?.count, 4)
        for goal in goals { equal(desk.frame(goal.window.id), goal.place) }
    }
    await test("a stubborn window is left alone after a few tries, and without the shortcut nothing happens") {
        let desk = Desk([CGRect(x: 50, y: 60, width: 500, height: 400), CGRect(x: 90, y: 80, width: 640, height: 400)])
        desk.stuck = [2]
        equal(desk.mover.move(goals(desk, .leftRight)), [1]); expect(desk.runs < 8)
        desk.isGone = true
        expect(desk.mover.move(goals(desk, .leftRight)) == nil)
        equal(Desk([]).mover.move([]), [])
    }
    await test("the answer of the shortcut") {
        equal(WindowShortcut.lines("Square Away 1\n0|33|800|600\n5|5|42|42\n"), ["0|33|800|600", "5|5|42|42"]); equal(WindowShortcut.lines("Square Away 1"), [])
        expect(WindowShortcut.lines("Square Away 0\n0|33|800|600") == nil, "an older one has to be added anew"); expect(WindowShortcut.lines("") == nil)
        equal(ShortcutMover.frame("-10,5|33|800|600.25"), CGRect(x: -10.5, y: 33, width: 800, height: 600.25)); expect(ShortcutMover.frame("a|b|c|d") == nil)
    }
    await test("the shortcut is written so that every action finds what it needs") {
        let file = try PropertyListSerialization.propertyList(from: ShortcutRecipe.windows(), options: [], format: nil) as? [String: Any]
        let actions = file?["WFWorkflowActions"] as? [[String: Any]] ?? []
        expect(actions.count > 30)
        var known: Set<String> = [], open: [String] = []
        /// Every result that is used anywhere inside.
        func used(_ value: Any) -> [String] {
            if let part = value as? [String: Any] { return [part["OutputUUID"] as? String].compactMap { $0 } + part.values.flatMap(used) }
            return (value as? [Any])?.flatMap(used) ?? []
        }
        for action in actions {
            let values = action["WFWorkflowActionParameters"] as? [String: Any] ?? [:]
            for id in used(values) { expect(known.contains(id), "\(action["WFWorkflowActionIdentifier"] ?? "") uses what is not there yet") }
            if let id = values["UUID"] as? String { expect(known.insert(id).inserted, "every number once") }
            if let group = values["GroupingIdentifier"] as? String, let mode = values["WFControlFlowMode"] as? Int {
                if mode == 0 { open.append(group) } else { equal(open.last, group, "the blocks lie in one another"); if mode == 2 { open.removeLast() } }
            }
        }
        equal(open, [])
        let step = try JSONSerialization.jsonObject(with: JSONEncoder().encode(WindowShortcut.Step(n: 2, at: "0|33|800|600", what: .size, CGRect(x: 1, y: 2, width: 3, height: 4)))) as? [String: Any]
        equal(step?["what"] as? String, "size"); equal(step?["w"] as? Int, 3); equal(step?["n"] as? Int, 2)
    }
}
