// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit

/// Arranges the windows of all programs and the one of Square Away, remembers how they stand and puts them back.
@MainActor
final class WindowKeeper: ObservableObject {
    struct Options: Sendable {
        var layout = WindowLayout.center
        var size = WindowLayout.Size()
        var gap = 0
        /// Programs with a place of their own.
        var own: [String: WindowLayout] = [:]
        /// Programs whose windows stay where they are.
        var untouched: Set<String> = []
        /// Minimized windows are brought back and arranged as well. Only with the full permission.
        var takesMinimized = false
        /// Windows in full screen come back to the desktop first. Only where macOS lets me touch their programs.
        var takesFullScreen = false

        /// Where the windows of one display belong, from the front to the back. Nil: the window stays as it is.
        func places(_ apps: [String], in area: CGRect) -> [CGRect?] {
            let common = apps.indices.filter { own[apps[$0]] == nil && !untouched.contains(apps[$0]) }
            var places = [CGRect?](repeating: nil, count: apps.count)
            for (index, place) in zip(common, layout.frames(common.count, in: area, size: size, gap: gap)) { places[index] = place }
            for (index, app) in apps.enumerated() { if let layout = own[app] { places[index] = layout.frames(1, in: area, size: size, gap: gap).first } }
            return places
        }

        func isCentered(_ app: String) -> Bool { (own[app] ?? layout) == .center }
    }

    struct Outcome: Equatable, Sendable {
        var done = 0
        /// Windows that would not go where they were told.
        var stubborn = 0
        /// Programs whose windows have stayed in full screen, mostly because macOS does not let me touch them.
        var fullScreen: [String] = []
    }

    /// The displays and what stands on them, for the picture on the page.
    struct Scene: Equatable, Sendable {
        struct Window: Equatable, Sendable { let app: String; let frame: CGRect; let display: Int }
        var areas: [WorkArea] = []
        var windows: [Window] = []
    }

    /// How the windows of other programs can be reached.
    enum Access: String, Sendable { case none, shortcut, full }

    /// What becomes of the shortcut that is being added.
    enum Helper: Equatable { case idle, preparing, waiting, failed }

    @Published private(set) var access: Access { didSet { AppPaths.defaults.set(access.rawValue, forKey: Self.key) } }
    @Published private(set) var helper = Helper.idle
    @Published private(set) var isBusy = false
    @Published private(set) var scene = Scene()
    /// The windows can go back to where they stood before the last arranging.
    @Published private(set) var canUndo = false
    /// The shortcut has just been added.
    var onReady: () -> Void = {}

    private static let key = "windowAccess"
    private let queue = DispatchQueue(label: "com.ofkarat.squareaway.windows", qos: .userInitiated)
    /// The window of Square Away, if it is to be seen. It is moved here and not by the way the others are.
    var own: () -> NSWindow? = { nil }
    private var before: [WindowGoal] = []
    private var adding: Task<Void, Never>?
    /// Until when macOS is not asked about a program again.
    private var answered: [String: Date] = [:]
    private var asking: Task<Void, Never>?

    init() { access = AppPaths.defaults.string(forKey: Self.key).flatMap(Access.init) ?? .none }

    private func work<T: Sendable>(_ body: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { next in queue.async { next.resume(returning: body()) } }
    }

    private func busy<T: Sendable>(_ body: @escaping @Sendable () -> T) async -> T {
        isBusy = true
        defer { isBusy = false }
        return await work(body)
    }

    // MARK: Access

    /// Asks nobody: the shortcut either answers or not.
    @discardableResult
    func checkAccess() async -> Access {
        let now = await work { () -> Access in WindowRights.isFull ? .full : WindowShortcut.run([]) != nil ? .shortcut : .none }
        if now != access { access = now }
        return now
    }

    /// Lets Apple's app Shortcuts show the shortcut, and waits until the user has added it.
    func addShortcut() {
        guard helper == .idle || helper == .failed else { return }
        helper = .preparing
        adding = Task {
            guard await work({ WindowShortcut.offer() }) else { return helper = .failed }
            guard !Task.isCancelled else { return }
            helper = .waiting
            for _ in 0..<150 {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard !Task.isCancelled else { return }
                if await checkAccess() != .none {
                    helper = .idle
                    await work { WindowShortcut.tidy() }
                    journal(J("The shortcut for windows works"))
                    return onReady()
                }
            }
            helper = .idle
        }
    }

    func stopAdding() {
        adding?.cancel()
        adding = nil
        helper = .idle
    }

    /// Lets macOS ask about the programs that may not be touched. "next" is called when they may be. False: nobody is asked now,
    /// or macOS knows only one permission for everything.
    func ask(about apps: [String], next: @escaping () -> Void) -> Bool {
        let now = Date(), new = apps.filter { app in !WindowRights.reaches(app) && answered[app].map { $0 > now } != true }
        guard WindowRights.isDivided, !new.isEmpty else { return false }
        // A permission for one program lasts until the next day, one for several an hour.
        let end = new.count > 1 ? now.addingTimeInterval(3600) : Calendar.current.startOfDay(for: now).addingTimeInterval(86_400)
        for app in new { answered[app] = end }
        Task.detached { WindowRights.ask(about: new) }
        asking?.cancel()
        asking = Task {
            var given = 0
            for _ in 0..<120 where given < new.count {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled else { return }
                let now = new.filter(WindowRights.reaches).count
                if now > given, !isBusy { given = now; next() }
            }
        }
        return true
    }

    /// The next question comes at once, whenever the last one was.
    func forgetAnswers() { answered = [:] }

    // MARK: Looking

    private static var programs: [pid_t: String] {
        let open = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !$0.isTerminated }
        return Dictionary(open.compactMap { app in app.bundleIdentifier.flatMap { $0 == AppsKeeper.own ? nil : (app.processIdentifier, $0) } }) { one, _ in one }
    }

    /// Whose windows count: those of the open programs, and of Square Away only the main one.
    private struct Crowd: Sendable {
        var programs: [pid_t: String]
        let own: ScreenWindow?

        func name(_ window: ScreenWindow) -> String? { window.id == own?.id ? AppsKeeper.own : programs[window.pid] }
        /// The list of macOS is a moment behind: where the own window stands is known better here.
        var windows: [ScreenWindow] { ScreenWindow.all().filter { name($0) != nil }.map { $0.id == own?.id ? own ?? $0 : $0 } }
    }

    private var crowd: Crowd {
        let height = NSScreen.screens.first?.frame.maxY ?? 0
        return Crowd(programs: Self.programs, own: own().flatMap { $0.styleMask.contains(.fullScreen) ? nil : $0 }.map { window in
            ScreenWindow(id: CGWindowID(window.windowNumber), pid: getpid(), frame: CGRect(x: window.frame.minX, y: height - window.frame.maxY, width: window.frame.width, height: window.frame.height))
        })
    }

    /// Those that may be moved: in the trial mode nobody but Square Away itself.
    private var movable: Crowd {
        var crowd = crowd
        if DryRun.isOn { crowd.programs = [:] }
        return crowd
    }

    /// The windows as they stand now, for the picture.
    func look() async {
        let crowd = crowd, displays = WorkArea.all()
        guard !displays.isEmpty else { return }
        let scene = await work {
            Scene(areas: displays, windows: crowd.windows.map { .init(app: crowd.name($0) ?? "", frame: $0.frame, display: WorkArea.home(of: $0.frame, displays)) })
        }
        if scene != self.scene { self.scene = scene }
    }

    /// The size of the front window of another program, as parts of the free area.
    func frontSize() -> WindowLayout.Size? {
        let displays = WorkArea.all(), programs = Self.programs
        guard let front = ScreenWindow.all().first(where: { programs[$0.pid] != nil })?.frame, !displays.isEmpty else { return nil }
        let area = displays[WorkArea.home(of: front, displays)].free
        func part(_ value: CGFloat) -> Double { min(max((Double(value) * 100).rounded() / 100, WindowLayout.Size.range.lowerBound), 1) }
        return WindowLayout.Size(width: part(front.width / area.width), height: part(front.height / area.height))
    }

    // MARK: Arranging

    /// Nil: the windows cannot be reached any more.
    func arrange(_ options: Options) async -> Outcome? {
        let rest = options.takesFullScreen ? await leaveFullScreen { !options.untouched.contains($0) } : []
        if access == .full, options.takesMinimized {
            let pids = movable.programs.filter { !options.untouched.contains($0.value) }.map(\.key)
            await busy { DirectMover.bringBack(pids) }
        }
        // Only now: with fewer windows in it the Dock may be higher than before.
        let crowd = movable, displays = WorkArea.all(), fixed = FullScreen(ScreenWindow.everywhere(), front: ScreenWindow.all(), displays).fixed
        guard !displays.isEmpty else { return Outcome() }
        let goals = await busy { () -> [WindowGoal] in
            var goals: [WindowGoal] = []
            // What is still in full screen stays there.
            let windows = crowd.windows.filter { !fixed.contains($0.id) }
            for (number, area) in displays.enumerated() {
                let here = windows.filter { WorkArea.home(of: $0.frame, displays) == number }, apps = here.map { crowd.name($0) ?? "" }
                for ((window, app), place) in zip(zip(here, apps), options.places(apps, in: area.free)) {
                    if let place { goals.append(WindowGoal(window: window, place: place, isCentered: options.isCentered(app))) }
                }
            }
            return goals
        }
        var outcome = await carry(out: goals, remembers: true)
        outcome?.fullScreen = rest
        return outcome
    }

    /// Windows in full screen come back to the desktop, where macOS lets me touch their programs. The others are named.
    private func leaveFullScreen(_ isMeant: (String) -> Bool) async -> [String] {
        if let window = own(), window.styleMask.contains(.fullScreen), isMeant(AppsKeeper.own) {
            window.toggleFullScreen(nil)
            for _ in 0..<40 where window.styleMask.contains(.fullScreen) { try? await Task.sleep(nanoseconds: 100_000_000) }
        }
        let programs = movable.programs.filter { isMeant($0.value) }, areas = WorkArea.all()
        func whole() -> Set<pid_t> { Set(FullScreen(ScreenWindow.everywhere(), front: ScreenWindow.all(), areas).windows.map(\.pid)).filter { programs[$0] != nil } }
        let open = whole().filter { WindowRights.reaches(programs[$0] ?? "") }
        if !open.isEmpty {
            let count = await busy { DirectMover.leaveFullScreen(open, on: areas) }
            journal(J("Windows back from full screen: %ld", count))
        }
        return Set(whole().compactMap { programs[$0] }).sorted()
    }

    /// Every window goes back to where it stood before the last arranging.
    func undo() async -> Outcome? {
        let now = await work { ScreenWindow.all() }, own = movable.own?.id
        // The window is somewhere else by now, and that is where it is looked for. One of Square Away may have been closed.
        let goals = before.filter { $0.window.pid != getpid() || $0.window.id == own }.map { goal in
            WindowGoal(window: now.first { $0.id == goal.window.id } ?? goal.window, place: goal.place)
        }
        return await carry(out: goals, remembers: false)
    }

    private func carry(out goals: [WindowGoal], remembers: Bool) async -> Outcome? {
        let access = access, mine = goals.filter { $0.window.pid == getpid() }, others = goals.filter { $0.window.pid != getpid() }
        for goal in mine { place(goal) }
        guard let there = others.isEmpty ? [] : await busy({ access == .full ? DirectMover.move(others) : ShortcutMover().move(others) }) else {
            self.access = .none
            return nil
        }
        // A window that stood where it belongs already keeps its way back from the time before.
        before = remembers ? goals.map { goal in
            let stood = goal.window.frame, isThere = stood.origin.isNear(goal.origin(for: stood.size))
            return isThere ? before.first { $0.window.id == goal.window.id } ?? WindowGoal(window: goal.window, place: stood) : WindowGoal(window: goal.window, place: stood)
        } : []
        canUndo = !before.isEmpty
        let outcome = Outcome(done: mine.count + there.count, stubborn: others.count - there.count)
        journal(J("Arranged windows: %1$ld, would not go: %2$ld", outcome.done, outcome.stubborn))
        Task { await look() }
        return outcome
    }

    /// The window of Square Away needs nobody's help.
    private func place(_ goal: WindowGoal) {
        guard let window = own(), let height = NSScreen.screens.first?.frame.maxY else { return }
        let displays = WorkArea.all()
        guard !displays.isEmpty else { return }
        let frame = goal.frame(atLeast: window.minSize, in: displays[WorkArea.home(of: goal.place, displays)].free)
        window.setFrame(CGRect(x: frame.minX, y: height - frame.maxY, width: frame.width, height: frame.height), display: true)
    }

    // MARK: Saved layouts

    /// With the full permission the names of the windows help to tell them apart later.
    func remember(_ name: String) async -> SavedLayout {
        let crowd = crowd, displays = WorkArea.all(), access = access
        let records = await busy { () -> [WindowRecord] in
            guard !displays.isEmpty else { return [] }
            let windows = crowd.windows, titles = Self.titles(windows, crowd, access)
            var numbers: [pid_t: Int] = [:]
            return windows.map { window in
                defer { numbers[window.pid, default: 0] += 1 }
                return WindowRecord(app: crowd.name(window) ?? "", title: titles[window.id] ?? "", number: numbers[window.pid] ?? 0, frame: window.frame, area: displays[WorkArea.home(of: window.frame, displays)].free)
            }
        }
        journal(J("Layout saved, windows: %ld", records.count))
        return SavedLayout(name: name, date: Date(), displays: displays.map(\.frame), windows: records)
    }

    nonisolated private static func titles(_ windows: [ScreenWindow], _ crowd: Crowd, _ access: Access) -> [CGWindowID: String] {
        access == .full ? DirectMover.titles(windows.filter { $0.id != crowd.own?.id }) : [:]
    }

    func restore(_ layout: SavedLayout, takesFullScreen: Bool = false) async -> Outcome? {
        let known = Set(layout.windows.map(\.app)), access = access
        let rest = takesFullScreen ? await leaveFullScreen(known.contains) : []
        var crowd = movable
        crowd.programs = crowd.programs.filter { known.contains($0.value) }
        if access == .full { await busy { [crowd] in DirectMover.bringBack(Array(crowd.programs.keys)) } }
        let displays = WorkArea.all()
        guard !displays.isEmpty else { return Outcome() }
        let goals = await busy { [crowd] () -> [WindowGoal] in
            let windows = crowd.windows, titles = Self.titles(windows, crowd, access)
            return zip(windows, layout.match(windows.map { (crowd.name($0) ?? "", titles[$0.id] ?? "") })).compactMap { window, place in
                place.map { WindowGoal(window: window, place: layout.frame(of: layout.windows[$0], on: displays)) }
            }
        }
        var outcome = await carry(out: goals, remembers: true)
        outcome?.fullScreen = rest
        return outcome
    }
}
