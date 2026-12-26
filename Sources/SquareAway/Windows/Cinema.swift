// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit

/// A film that goes to full screen on the display of the Mac is shown on the connected one, and afterwards its window comes back.
///
/// macOS lets no window in full screen change its display. So the window leaves full screen, goes over with the same size and gets
/// the same click once more: the button of the player lies under the same spot of the window. A player is told directly.
/// Only the last click in a browser is remembered, for a moment and nowhere but here. No key is ever read.
@MainActor
final class Cinema {
    struct Click: Equatable, Sendable {
        let place: CGPoint
        /// Two for a double click.
        let count: Int
        let time: Date
        /// The window that was hit, as it stood then.
        let window: ScreenWindow
        /// The browser was in full screen itself, with its tabs and its address. After the film it goes back there.
        var isWhole = false

        /// Below the title, the tabs and the address. The green button is up there, and that is no film.
        var isInPage: Bool { place.y - window.frame.minY >= 75 }

        /// The same spot of the window at another place. Nil: it has another size there, and something else may be under the spot.
        func place(in frame: CGRect) -> CGPoint? {
            frame.size.isNear(window.frame.size, 2) ? CGPoint(x: frame.minX + place.x - window.frame.minX, y: frame.minY + place.y - window.frame.minY) : nil
        }
    }

    /// What is to be shown on the other display: the window in full screen, and the click that has brought it there. A player needs none.
    struct Film: Equatable, Sendable {
        let screen: ScreenWindow
        let click: Click?
        /// The window that goes over. A browser may show a film in a window of its own.
        var window: CGWindowID { click?.window.id ?? screen.id }
    }

    /// Which window is over there because of a film, on which display, and where it stood on the Mac.
    private struct Show { let window: CGWindowID; let pid: pid_t; let old: CGRect; let isWhole: Bool; let display: String }

    /// Nil: films stay where they are.
    var target: DisplayTarget? { didSet { if target != oldValue { listen() } } }
    /// The windows are being arranged just now: a film that ends meanwhile was not ended by the user.
    var isArranging: () -> Bool = { false }

    private let queue = DispatchQueue(label: "com.ofkarat.squareaway.cinema", qos: .userInitiated)
    private var ear: Any?
    private var observer: NSObjectProtocol?
    private var browsers: [String] = []
    private var click: Click?
    /// In full screen on the Mac, and there is no other display yet.
    private var waiting: Film?
    private var show: Show?
    private var isMoving = false
    private var isLooking = false
    /// What was where the address is, when a browser in full screen was clicked. As soon as something else is there, it shows a film.
    private var tools: (place: CGPoint, piece: AXWindow.Piece?)?
    private var looking: Task<Void, Never>?
    private var watching: Task<Void, Never>?

    private func work<T: Sendable>(_ body: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { next in queue.async { next.resume(returning: body()) } }
    }

    // MARK: Listening

    private func listen() {
        if let ear { NSEvent.removeMonitor(ear) }
        if let observer { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        (ear, observer, click, waiting, show) = (nil, nil, nil, nil, nil)
        looking?.cancel()
        watching?.cancel()
        guard target != nil, !DryRun.isOn else { return }
        browsers = Browsers.all().map(\.id)
        ear = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            let count = event.clickCount
            MainActor.assumeIsolated { self?.clicked(count) }
        }
        observer = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.look() }
        }
    }

    private func clicked(_ count: Int) {
        guard !isMoving, WindowRights.isFull, let place = CGEvent(source: nil)?.location else { return }
        let time = Date(), area = Display.all().first(where: \.isOwn)?.area
        Task {
            // At once: in a moment the window will be larger.
            let window = await work { ScreenWindow.under(place) }
            guard let window, isBrowser(window.pid), let stand = await work({ Self.stand(of: window, area) }) else { return click = nil }
            (click, tools) = (Click(place: place, count: count, time: time, window: window, isWhole: stand.tools != nil), stand.tools)
            looking?.cancel()
            looking = Task {
                while !Task.isCancelled, !isMoving, Date().timeIntervalSince(time) < Self.patience {
                    try? await Task.sleep(nanoseconds: 200_000_000)
                    if !Task.isCancelled { look() }
                }
            }
        }
    }

    private struct Stand: Sendable { var tools: (place: CGPoint, piece: AXWindow.Piece?)? }

    /// How a browser stands: on the desktop or in full screen with its tools. Nil: in full screen without them. Then a film is on already,
    /// and the click was about something in it.
    private nonisolated static func stand(of window: ScreenWindow, _ area: WorkArea?) -> Stand? {
        guard let area, covers(window, area), AXWindow.fullScreen(window.pid, only: [window.id]) != nil else { return Stand() }
        guard let place = tools(of: window, ScreenWindow.front(), area) else { return nil }
        return Stand(tools: (place, AXWindow.piece(of: window.pid, at: place)))
    }

    /// A page kept as a program of its own belongs to its browser: "com.google.Chrome.app.abcdef".
    private func isBrowser(_ pid: pid_t) -> Bool {
        guard let id = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier else { return false }
        return browsers.contains { id == $0 || id.hasPrefix($0 + ".app.") }
    }

    /// A display was connected: a film that is in full screen on the Mac already goes over too.
    func displaysChanged() { look() }

    // MARK: Looking

    /// How long after the click full screen begins at the latest.
    private static let patience: TimeInterval = 1.8
    /// Programs that show films and nothing else.
    static let players: Set<String> = ["com.apple.QuickTimePlayerX", "com.apple.TV", "org.videolan.vlc", "com.colliderli.iina", "io.mpv", "com.firecore.infuse", "com.eltima.elmedia6", "com.eltima.elmedia-video-player",
                                       "com.movist.MovistPro", "com.cocoable.movist", "tv.plex.desktop", "org.xbmc.kodi", "com.smartcodeltd.stremio", "com.westbridge.stremio5-mac"]

    /// The whole display, or everything below the camera.
    nonisolated static func covers(_ window: ScreenWindow, _ area: WorkArea) -> Bool {
        let frame = window.frame, screen = area.frame
        return abs(frame.minX - screen.minX) <= 1.5 && abs(frame.maxX - screen.maxX) <= 1.5 && abs(frame.maxY - screen.maxY) <= 1.5 && frame.minY <= area.free.minY + 1.5
    }

    /// In full screen the tabs and the address are a strip of their own above the page, and this is a point in its lower part. Nil: there is
    /// none. For a film the strip may stay, with nothing in it.
    nonisolated static func tools(of window: ScreenWindow, _ front: [ScreenWindow], _ area: WorkArea) -> CGPoint? {
        front.first { $0.pid == window.pid && $0.id != window.id && $0.frame.width >= area.frame.width - 3 && (45...220).contains($0.frame.height) && $0.frame.minY <= area.free.minY + 30 && $0.frame.intersects(area.frame) }
            .map { CGPoint(x: $0.frame.midX, y: $0.frame.maxY - 18) }
    }

    /// The film among the windows that are to be seen on a display. A browser puts its tools away for one, and the click that has begun it was in
    /// the page. Whether it is in full screen indeed, only its program knows.
    static func film(_ front: [ScreenWindow], on area: WorkArea, click: Click?, now: Date, hasTools: Bool = false, isPlayer: (pid_t) -> Bool) -> Film? {
        for window in front where covers(window, area) {
            if isPlayer(window.pid) { return Film(screen: window, click: nil) }
            // Safari shows a film in a window of its own.
            if let click, click.window.pid == window.pid, click.isInPage, !hasTools || window.id != click.window.id, now.timeIntervalSince(click.time) <= patience + 0.3 { return Film(screen: window, click: click) }
        }
        return nil
    }

    private func look() {
        guard target != nil, !isMoving, !isLooking, show == nil, WindowRights.isFull, let area = Display.all().first(where: \.isOwn)?.area else { return }
        let click = click, tools = tools
        isLooking = true
        Task {
            // The browser is asked what is there now: not on the main thread.
            let (front, hasTools) = await work { () -> ([ScreenWindow], Bool) in
                let front = ScreenWindow.front()
                guard let click, let window = front.first(where: { $0.id == click.window.id }), Self.covers(window, area) else { return (front, false) }
                if let tools { return (front, AXWindow.piece(of: window.pid, at: tools.place) == tools.piece) }
                return (front, Self.tools(of: window, front, area).flatMap { AXWindow.piece(of: window.pid, at: $0) }?.isTool ?? false)
            }
            isLooking = false
            found(front, hasTools)
        }
    }

    private func found(_ front: [ScreenWindow], _ hasTools: Bool) {
        let displays = Display.all()
        guard let target, !isMoving, show == nil, let here = displays.first(where: \.isOwn) else { return }
        if let film = waiting, !front.contains(film.screen) { waiting = nil }
        let film = waiting ?? Self.film(front, on: here.area, click: click, now: Date(), hasTools: hasTools) { Self.players.contains(NSRunningApplication(processIdentifier: $0)?.bundleIdentifier ?? "") }
        guard let film else { return }
        guard let there = target.find(displays), !there.isOwn else { return waiting = film }
        begin(film, on: there, displays.map(\.area))
    }

    private func begin(_ film: Film, on display: Display, _ areas: [WorkArea]) {
        isMoving = true
        looking?.cancel()
        waiting = nil
        Task {
            let result = await work { Projector.show(film, on: display.area, of: areas) }
            (click, isMoving) = (nil, false)
            // It was not in full screen at all.
            guard let result else { return }
            journal(result.isShown ? J("A film is shown on the display: %@", display.name) : J("A film did not go to full screen on the display: %@", display.name))
            guard let old = result.old else { return }
            let show = Show(window: film.window, pid: film.screen.pid, old: old, isWhole: film.click?.isWhole ?? false, display: display.id)
            self.show = show
            watching = Task { await watch(show, hasBegun: result.isShown) }
        }
    }

    // MARK: The end

    /// Until the film is in full screen no more. Then its window goes back to the Mac. "hasBegun": otherwise the user has a minute to press the button over there.
    private func watch(_ show: Show, hasBegun: Bool) async {
        var hasBegun = hasBegun
        let end = Date().addingTimeInterval(60)
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled else { return }
            let displays = Display.all()
            guard let there = displays.first(where: { $0.id == show.display }), let here = displays.first(where: \.isOwn), NSRunningApplication(processIdentifier: show.pid)?.isTerminated == false, !isArranging() else { break }
            // It may be on a desktop that is not in front just now.
            let windows = ScreenWindow.everywhere()
            if Projector.isWhole(show.pid, windows, on: there.area) { hasBegun = true; continue }
            if !hasBegun, Date() < end, windows.contains(where: { $0.id == show.window && $0.frame.intersects(there.area.frame) }) { continue }
            guard hasBegun else { break }
            isMoving = true
            await work { Projector.bringBack(show.window, show.pid, to: show.old, isWhole: show.isWhole, on: here.area, from: there.area) }
            isMoving = false
            break
        }
        if !Task.isCancelled { self.show = nil }
    }
}

/// Moves the window of a film. Every step waits for another program: never on the main thread.
private enum Projector {
    /// "isShown": the film is in full screen on the other display. "old": its window has gone there from this place on the Mac.
    struct Result { var isShown = false, old: CGRect? }

    /// Nil: the film was in full screen nowhere.
    static func show(_ film: Cinema.Film, on area: WorkArea, of areas: [WorkArea]) -> Result? {
        let pid = film.screen.pid, isWhole = film.click?.isWhole == true
        // On its way to full screen a window does not listen, and that takes most of a second.
        if let click = film.click { usleep(UInt32(max(0, 0.9 - Date().timeIntervalSince(click.time)) * 1_000_000)) }
        guard let screen = whole(pid, on: areas), let large = AXWindow.fullScreen(pid, only: [screen]) else { return nil }
        if !large.leaveFullScreen() { press(escape, pid) }
        // Where the film had a window of its own, the browser is still in full screen after it.
        if isWhole, film.window != screen, standing(film.window, for: 3) != nil { _ = AXWindow.fullScreen(pid, only: [film.window])?.leaveFullScreen() }
        guard let window = standing(film.window, for: 3, { now in film.click.map { isWhole ? !now.isNear($0.window.frame, 2) : now.size.isNear($0.window.frame.size, 2) } ?? true }),
              let open = AXWindow.all(pid), let index = AXWindow.find(window.id, window.frame, open) else { return Result() }
        // With the size the page had when it was clicked, the button of the player is under the same spot again.
        let old = areas[WorkArea.home(of: window.frame, areas)].free, page = ScreenWindow(id: window.id, pid: pid, frame: CGRect(origin: window.frame.origin, size: film.click?.window.frame.size ?? window.frame.size))
        let goal = Arrival.same.goal(page, from: old, to: area.free, size: .init(), gap: 0)
        go(open[index], WindowGoal(window: window, place: goal.place, area: goal.area, hold: goal.hold))
        open[index].raise()
        NSRunningApplication(processIdentifier: pid)?.activate()
        guard let click = film.click else {
            open[index].goFullScreen()
            return Result(isShown: becomesWhole(pid, on: area), old: window.frame)
        }
        guard let now = standing(window.id, for: 1), let spot = click.place(in: now.frame), area.free.contains(spot) else {
            // Too large for the display: the button is somewhere else now. The user presses it there.
            open[index].place(Arrival.fill.goal(window, from: old, to: area.free, size: .init(), gap: 0))
            return Result(old: window.frame)
        }
        let pointer = CGEvent(source: nil)?.location
        defer { if let pointer, CGEvent(source: nil)?.location.isNear(spot, 3) == true { point(at: pointer) } }
        for pause in [UInt32(250_000), 600_000] {
            // The buttons of a player come when the pointer moves.
            point(at: CGPoint(x: spot.x - 9, y: spot.y - 9))
            usleep(40_000)
            point(at: spot)
            usleep(pause)
            guard ScreenWindow.under(spot)?.id == window.id else { break }
            for number in 1...click.count { press(at: spot, number) }
            if becomesWhole(pid, on: area) { return Result(isShown: true, old: window.frame) }
        }
        return Result(old: window.frame)
    }

    /// Back to the display of the Mac, where it stood before.
    static func bringBack(_ id: CGWindowID, _ pid: pid_t, to old: CGRect, isWhole: Bool, on area: WorkArea, from other: WorkArea) {
        guard let window = standing(id, for: 3), let open = AXWindow.all(pid), let index = AXWindow.find(id, window.frame, open), !open[index].isFullScreen, other.frame.intersects(window.frame) else { return }
        go(open[index], WindowGoal(window: window, place: old, area: area.free))
        if isWhole { open[index].goFullScreen() }
    }

    private static func go(_ window: AXWindow, _ goal: WindowGoal) {
        DirectMover.cross([goal])
        window.place(goal)
    }

    /// The window in full screen, as soon as it stands still. On the way there macOS shows a picture of it, in another window.
    private static func whole(_ pid: pid_t, on areas: [WorkArea]) -> CGWindowID? {
        var last: ScreenWindow?, still = 0
        for _ in 0..<30 {
            let now = ScreenWindow.front().first { window in window.pid == pid && areas.contains { Cinema.covers(window, $0) } && AXWindow.fullScreen(pid, only: [window.id]) != nil }
            still = now != nil && now == last ? still + 1 : 0
            if still > 1 { return now?.id }
            last = now
            usleep(100_000)
        }
        return nil
    }

    /// The window as soon as it stands still. "suits": it may still have the size of full screen.
    private static func standing(_ id: CGWindowID, for seconds: Double, _ suits: (CGRect) -> Bool = { _ in true }) -> ScreenWindow? {
        var last: ScreenWindow?, isStill = 0
        for _ in 0..<Int(seconds / 0.1) {
            let now = ScreenWindow.all().first { $0.id == id }
            isStill = now != nil && now == last ? isStill + 1 : 0
            if isStill > 1, let now, suits(now.frame) { return now }
            last = now
            usleep(100_000)
        }
        return isStill > 1 ? last : nil
    }

    /// A window of the program covers the whole display, the place of the menu bar too.
    static func isWhole(_ pid: pid_t, _ windows: [ScreenWindow], on area: WorkArea) -> Bool { windows.contains { $0.pid == pid && $0.frame.isNear(area.frame, 2) } }

    private static func becomesWhole(_ pid: pid_t, on area: WorkArea) -> Bool {
        for _ in 0..<25 {
            usleep(100_000)
            if isWhole(pid, ScreenWindow.all(), on: area) { return true }
        }
        return false
    }

    // MARK: Hands

    private static let escape: CGKeyCode = 53

    private static func point(at place: CGPoint) {
        CGEvent(mouseEventSource: CGEventSource(stateID: .hidSystemState), mouseType: .mouseMoved, mouseCursorPosition: place, mouseButton: .left)?.post(tap: .cghidEventTap)
    }

    /// "number": the second one of a double click says that it is the second.
    private static func press(at place: CGPoint, _ number: Int) {
        for type in [CGEventType.leftMouseDown, .leftMouseUp] {
            let event = CGEvent(mouseEventSource: CGEventSource(stateID: .hidSystemState), mouseType: type, mouseCursorPosition: place, mouseButton: .left)
            event?.setIntegerValueField(.mouseEventClickState, value: Int64(number))
            event?.post(tap: .cghidEventTap)
            usleep(60_000)
        }
    }

    private static func press(_ key: CGKeyCode, _ pid: pid_t) {
        for isDown in [true, false] { CGEvent(keyboardEventSource: CGEventSource(stateID: .hidSystemState), virtualKey: key, keyDown: isDown)?.postToPid(pid) }
    }
}
