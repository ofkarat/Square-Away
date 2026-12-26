// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit

/// Arranges the windows of all programs and the one of Square Away, remembers how they stand and puts them back.
@MainActor
final class WindowKeeper: ObservableObject {
    struct Options: Sendable {
        var layout = WindowLayout.center
        var size = WindowLayout.Size()
        var gap = 0
        /// The space is the one of macOS, and where it has a command for a place, it does the rest itself.
        var isLikeSystem = false
        /// Programs with a place of their own.
        var own: [String: WindowLayout] = [:]
        /// Programs whose windows stay where they are.
        var untouched: Set<String> = []
        /// Programs with a display of their own.
        var homes: [String: DisplayTarget] = [:]
        /// Minimized windows are brought back and arranged as well. Only with the full permission.
        var takesMinimized = false
        /// Windows in full screen come back to the desktop first. Only where macOS lets me touch their programs.
        var takesFullScreen = false
        /// One program after another: how many were there before. Windows that share the display take four places in turn. Nil: all windows are there at once.
        var turn: Int?

        /// Where the windows of one display belong, from the front to the back. Nil: the window stays as it is.
        func places(_ apps: [String], in area: CGRect) -> [CGRect?] {
            let common = apps.indices.filter { own[apps[$0]] == nil && !untouched.contains(apps[$0]) }
            var places = [CGRect?](repeating: nil, count: apps.count)
            let shared = layout.frames(turn == nil ? common.count : 4, in: area, size: size, gap: gap)
            for (number, index) in common.enumerated() { places[index] = shared[(number + (turn ?? 0)) % shared.count] }
            for (index, app) in apps.enumerated() { if let layout = own[app] { places[index] = layout.frames(1, in: area, size: size, gap: gap).first } }
            return places
        }

        /// How a window stands in its place when it cannot fill it.
        func hold(_ app: String, _ place: CGRect, in area: CGRect) -> Hold { (own[app] ?? layout).hold(place, in: area, gap: gap) }

        func goal(_ window: ScreenWindow, _ app: String, _ place: CGRect, in area: CGRect) -> WindowGoal {
            let command = isLikeSystem ? WindowLayout.single(place, in: area, gap: gap).flatMap(SystemTiles.command) : nil
            return WindowGoal(window: window, place: place, area: area, hold: hold(app, place, in: area), command: command)
        }

        /// On which of the displays a window belongs. "now": where it stands.
        func display(_ app: String, now: Int, _ displays: [Display]) -> Int {
            guard !untouched.contains(app), let home = homes[app]?.find(displays) else { return now }
            return displays.firstIndex { $0.id == home.id } ?? now
        }
    }

    struct Outcome: Equatable, Sendable {
        var done = 0
        /// Programs with windows that would not go where they were told.
        var stubborn: [String] = []
        /// Programs whose windows have stayed in full screen, mostly because macOS does not let me touch them.
        var fullScreen: [String] = []
        /// Some places are on a display where Apple's app Shortcuts does not go.
        var isOutOfReach = false
    }

    /// The displays and what stands on them, for the picture on the page.
    struct Scene: Equatable, Sendable {
        struct Window: Equatable, Sendable {
            let app: String
            let frame: CGRect
            let display: Int
            /// In full screen, maybe on a desktop of its own that is not in front just now.
            var isWhole = false
        }
        var displays: [Display] = []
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
    /// Where windows stood on the display of the Mac before they went to another one: there they come back to.
    private var origins: [CGWindowID: CGRect] = [:]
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
        func only(_ apps: Set<String>) -> Crowd { Crowd(programs: programs.filter { apps.contains($0.value) }, own: apps.contains(AppsKeeper.own) ? own : nil) }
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

    /// The windows as they stand now, for the picture. Those in full screen are there too, on whatever desktop they are.
    func look() async {
        let crowd = crowd, displays = Display.all(), areas = displays.map(\.area), everywhere = ScreenWindow.everywhere()
        guard !displays.isEmpty else { return }
        let scene = await work { () -> Scene in
            let windows = crowd.windows, large = FullScreen(everywhere, front: ScreenWindow.all(), areas), whole = Set(large.windows.map(\.id)), front = Set(windows.map(\.id))
            // The strips above them are no windows of their own.
            let shown = windows.filter { !large.fixed.contains($0.id) || whole.contains($0.id) } + large.windows.filter { !front.contains($0.id) && crowd.name($0) != nil }
            return Scene(displays: displays, windows: shown.map { .init(app: crowd.name($0) ?? "", frame: $0.frame, display: WorkArea.home(of: $0.frame, areas), isWhole: whole.contains($0.id)) })
        }
        if scene != self.scene { self.scene = scene }
    }

    /// The window the user is working in, one of Square Away included.
    var front: ScreenWindow? {
        let crowd = crowd, pid = NSWorkspace.shared.frontmostApplication?.processIdentifier, windows = crowd.windows
        return windows.first { $0.pid == pid } ?? windows.first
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

    /// "apps": only the windows of these programs, without a way back and without a line in the log. Nil: the windows cannot be reached any more.
    func arrange(_ options: Options, only apps: Set<String>? = nil) async -> Outcome? {
        func isMeant(_ app: String) -> Bool { !options.untouched.contains(app) && apps?.contains(app) != false }
        let rest = options.takesFullScreen ? await leaveFullScreen(isMeant) : []
        if access == .full, options.takesMinimized {
            let pids = movable.programs.filter { isMeant($0.value) }.map(\.key)
            await busy { DirectMover.bringBack(pids) }
        }
        // Only now: with fewer windows in it the Dock may be higher than before.
        let crowd = apps.map(movable.only) ?? movable, displays = Display.all(), areas = displays.map(\.area), fixed = FullScreen(ScreenWindow.everywhere(), front: ScreenWindow.all(), areas).fixed
        guard !displays.isEmpty else { return Outcome() }
        let goals = await busy { () -> [WindowGoal] in
            var goals: [WindowGoal] = []
            // What is still in full screen stays there.
            let windows = crowd.windows.filter { !fixed.contains($0.id) }.map { window -> (window: ScreenWindow, app: String, display: Int) in
                let app = crowd.name(window) ?? ""
                return (window, app, options.display(app, now: WorkArea.home(of: window.frame, areas), displays))
            }
            for (number, area) in areas.map(\.free).enumerated() {
                let here = windows.filter { $0.display == number }
                for (item, place) in zip(here, options.places(here.map(\.app), in: area)) {
                    if let place { goals.append(options.goal(item.window, item.app, place, in: area)) }
                }
            }
            return goals
        }
        var outcome = await carry(out: goals, remembers: apps == nil, isQuiet: apps != nil)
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
            let count = await busy { DirectMover.leaveFullScreen(open) }
            journal(J("Windows back from full screen: %ld", count))
        }
        return Set(whole().compactMap { programs[$0] }).sorted()
    }

    /// Every window goes back to where it stood before the last arranging.
    func undo() async -> Outcome? {
        // One that has gone over in full screen is in full screen there too.
        let ids = Set(before.map(\.window.id)), areas = WorkArea.all(), whole = FullScreen(ScreenWindow.everywhere(), front: ScreenWindow.all(), areas).windows.filter { ids.contains($0.id) }
        if !whole.isEmpty { _ = await busy { DirectMover.leaveFullScreen(Set(whole.map(\.pid)), only: ids) } }
        let now = await work { ScreenWindow.all() }, own = movable.own?.id
        // The window is somewhere else by now, and that is where it is looked for. One of Square Away may have been closed.
        let goals = before.filter { $0.window.pid != getpid() || $0.window.id == own }.map { goal in
            WindowGoal(window: now.first { $0.id == goal.window.id } ?? goal.window, place: goal.place)
        }
        return await carry(out: goals, remembers: false)
    }

    private func carry(out goals: [WindowGoal], remembers: Bool, isQuiet: Bool = false) async -> Outcome? {
        let access = access, mine = goals.filter { $0.window.pid == getpid() }, rest = goals.filter { $0.window.pid != getpid() }
        let others = access == .full ? rest : rest.filter { $0.place.minX >= 0 && $0.place.minY >= 0 }
        for goal in mine { place(goal) }
        guard let moved = others.isEmpty ? Moved() : await busy({ access == .full ? DirectMover.move(others) : ShortcutMover().move(others).map { Moved(there: $0) } }) else {
            self.access = .none
            return nil
        }
        // A window that stood where it belongs already keeps its way back from the time before.
        before = remembers ? goals.map { goal in
            let stood = goal.window.frame, isThere = stood.origin.isNear(goal.origin(for: stood.size))
            return isThere ? before.first { $0.window.id == goal.window.id } ?? WindowGoal(window: goal.window, place: stood) : WindowGoal(window: goal.window, place: stood)
        } : []
        canUndo = !before.isEmpty
        // One that was closed meanwhile has nothing to go for.
        let open = Set(ScreenWindow.all().map(\.id)), left = others.filter { open.contains($0.window.id) && !moved.there.contains($0.window.id) && !moved.spared.contains($0.window.id) }
        let programs = Set(left.map(\.window.pid)).compactMap(NSRunningApplication.init(processIdentifier:))
        let outcome = Outcome(done: mine.count + moved.there.count, stubborn: Set(programs.compactMap(\.bundleIdentifier)).sorted(), isOutOfReach: others.count < rest.count)
        if !isQuiet { journal(J("Arranged windows: %1$ld, would not go: %2$@", outcome.done, left.isEmpty ? "0" : Fmt.list(Set(programs.compactMap(\.localizedName)).sorted()))) }
        Task { await look() }
        return outcome
    }

    /// The window of Square Away needs nobody's help.
    private func place(_ goal: WindowGoal) {
        guard let window = own(), let height = NSScreen.screens.first?.frame.maxY else { return }
        let displays = WorkArea.all()
        guard !displays.isEmpty else { return }
        let frame = goal.frame(atLeast: window.minSize, in: goal.area ?? displays[WorkArea.home(of: goal.place, displays)].free)
        window.setFrame(CGRect(x: frame.minX, y: height - frame.maxY, width: frame.width, height: frame.height), display: true)
    }

    // MARK: Between displays

    /// Which windows are to go to another display.
    enum Load: Equatable, Sendable {
        /// All windows of these programs. "from": only those on this display.
        case programs(Set<String>, from: String? = nil)
        /// All windows on a display but the one of Square Away: somebody is pressing a button in it.
        case everything(from: String)
        case window(CGWindowID)

        func includes(_ window: ScreenWindow, _ app: String, on display: String) -> Bool {
            switch self {
            case .programs(let apps, let from): return apps.contains(app) && (from == nil || from == display)
            case .everything(let from): return from == display && app != AppsKeeper.own
            case .window(let id): return window.id == id
            }
        }
    }

    /// Brings windows to another display; what is there already stays as it is. A window in full screen comes back from it, goes over
    /// and is in full screen again. Nil: the windows cannot be reached any more.
    func send(_ loads: [(load: Load, to: DisplayTarget)], as arrival: Arrival, _ options: Options) async -> Outcome? {
        let displays = Display.all(), areas = displays.map(\.area), crowd = movable
        let ways = loads.compactMap { item in item.to.find(displays).flatMap { display in displays.firstIndex { $0.id == display.id } }.map { (load: item.load, to: $0) } }
        guard displays.count > 1, !ways.isEmpty else { return Outcome() }
        /// Nil: the window stays.
        @Sendable func way(_ window: ScreenWindow) -> (from: Int, to: Int)? {
            let home = WorkArea.home(of: window.frame, areas)
            guard let app = crowd.name(window), let way = ways.first(where: { $0.load.includes(window, app, on: displays[home].id) }), way.to != home else { return nil }
            return (home, way.to)
        }
        let whole = FullScreen(ScreenWindow.everywhere(), front: ScreenWindow.all(), areas).windows.filter { way($0) != nil }
        let open = whole.filter { WindowRights.reaches(crowd.name($0) ?? "") }, rest = Set(whole.compactMap(crowd.name)).subtracting(open.compactMap(crowd.name))
        if !open.isEmpty {
            let count = await busy { DirectMover.leaveFullScreen(Set(open.map(\.pid)), only: Set(open.map(\.id))) }
            journal(J("Windows back from full screen: %ld", count))
        }
        let fixed = FullScreen(ScreenWindow.everywhere(), front: ScreenWindow.all(), areas).fixed, windows = crowd.windows.filter { !fixed.contains($0.id) }
        let alive = Set(ScreenWindow.everywhere().map(\.id))
        origins = origins.filter { alive.contains($0.key) }
        let goals = windows.compactMap { window -> WindowGoal? in
            guard let way = way(window), let app = crowd.name(window) else { return nil }
            let old = areas[way.from].free, new = areas[way.to].free
            if displays[way.from].isOwn { origins[window.id] = window.frame }
            // Back on the Mac a window stands where it stood before. Everywhere a place of its own counts more.
            if displays[way.to].isOwn { return origins[window.id].map { WindowGoal(window: window, place: $0, area: new) } ?? Arrival.same.goal(window, from: old, to: new, size: options.size, gap: options.gap) }
            guard let place = options.own[app]?.frames(1, in: new, size: options.size, gap: options.gap).first else { return arrival.goal(window, from: old, to: new, size: options.size, gap: options.gap) }
            return options.goal(window, app, place, in: new)
        }
        var outcome = await carry(out: goals, remembers: true)
        if outcome != nil, !open.isEmpty { await busy { DirectMover.goFullScreen(open) } }
        outcome?.fullScreen = rest.sorted()
        return outcome
    }

    /// The front window of these programs, as soon as there is one and it stands still. "others": windows that do not count.
    func window(of apps: Set<String>, besides others: Set<CGWindowID> = [], within seconds: Double) async -> ScreenWindow? {
        var last: ScreenWindow?
        for _ in 0..<Int(seconds / 0.2) {
            let pids = Set(Self.programs.filter { apps.contains($0.value) }.map(\.key))
            // Splash screens and the like are small.
            let now = ScreenWindow.all().first { pids.contains($0.pid) && !others.contains($0.id) && $0.frame.width >= 300 && $0.frame.height >= 200 }
            if let now, now == last { return now }
            last = now
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        return last
    }

    /// The window of a program that has just been opened, as soon as it stands still and the Dock has made room for one more icon.
    /// "seconds": from when the program is ready, and some take their time until then.
    func settled(_ app: String, besides others: Set<CGWindowID>, within seconds: Double) async -> ScreenWindow? {
        var last: ScreenWindow?, areas: [WorkArea] = [], still = 0
        let start = Date()
        var end = start.addingTimeInterval(seconds)
        while Date() < end {
            let programs = NSWorkspace.shared.runningApplications.filter { $0.bundleIdentifier == app && !$0.isTerminated }, pids = Set(programs.map(\.processIdentifier))
            if programs.contains(where: { !$0.isFinishedLaunching }) { end = min(Date().addingTimeInterval(seconds), start.addingTimeInterval(60)) }
            let front = ScreenWindow.all(), free = WorkArea.all()
            func isIts(_ window: ScreenWindow) -> Bool { pids.contains(window.pid) && !others.contains(window.id) }
            // It may have opened in full screen, where it was the last time.
            let now = front.first(where: isIts) ?? FullScreen(ScreenWindow.everywhere(), front: front, free).windows.first(where: isIts)
            still = now != nil && now == last && free == areas ? still + 1 : 0
            if still > 3 { return now }
            (last, areas) = (now, free)
            try? await Task.sleep(nanoseconds: 150_000_000)
        }
        return last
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
            return zip(windows, layout.match(windows.map { (crowd.name($0) ?? "", titles[$0.id] ?? "") })).compactMap { window, number in
                guard let place = number.map({ layout.frame(of: layout.windows[$0], on: displays) }) else { return nil }
                return WindowGoal(window: window, place: place, area: displays[WorkArea.home(of: place, displays)].free)
            }
        }
        var outcome = await carry(out: goals, remembers: true)
        outcome?.fullScreen = rest
        return outcome
    }
}
