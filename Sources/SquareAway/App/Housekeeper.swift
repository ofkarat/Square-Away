// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit

/// What is open and chosen on the pages with the programs.
@MainActor
final class AppChoice: ObservableObject {
    enum Tab: Hashable { case open, sets, plan }
    enum Swap: Hashable { case one, pairs }

    @Published var tab = Tab.open
    @Published var swap = Swap.one
    @Published var apps: Set<String> = []

    /// The next window begins with the first of its tabs.
    func begin() {
        tab = .open
        swap = .one
    }
}

/// Everything the window, the menu bar, the keys and the rules can ask for, in one place.
@MainActor
final class Housekeeper {
    let settings: Settings
    let apps = AppsKeeper()
    let windows = WindowKeeper()
    let folders = FolderKeeper()
    let remover = Remover()
    let planner: Planner
    let choice = AppChoice()
    let notices = Notices()
    let cinema = Cinema()
    lazy var switcher = Switcher(apps: apps)
    lazy var tour = Tour(apps, windows)
    private lazy var pairs = PairSwitcher(apps: apps)
    /// Opens the window with a page.
    var show: (Page) -> Void = { _ in }
    /// What waits until the windows can be reached.
    private var waiting: (() -> Void)?
    /// The sets that were opened here last. Whether their pages and files are still there, not every program tells.
    private var opened: Set<UUID> = []
    /// The windows the rules have opened for their pages, and when a display was last taken away. One that is back within a quarter of an hour
    /// has only been asleep or badly plugged in: then the same window goes there, and no second one is opened.
    private var kept: [UUID: CGWindowID] = [:]
    private var displayLeft = Date.distantPast
    private var displayCount = NSScreen.screens.count

    init(settings: Settings, defaults: UserDefaults) {
        self.settings = settings
        planner = Planner(defaults: defaults)
        planner.perform = { [weak self] task in self?.perform(task) }
        apps.onEvent = { [weak self] kind, app in
            // What opens only for its place is no reason for a rule.
            guard let self, tour.stop == nil else { return }
            planner.happened(kind, app)
            if kind == .opened { sendHome(app) }
        }
        windows.onReady = { [weak self] in self?.windowsAreReady() }
        cinema.isArranging = { [weak self] in self.map { $0.windows.isBusy || $0.tour.stop != nil } ?? false }
    }

    // MARK: Programs

    var chosen: [AppRef] {
        apps.open.intersection(choice.apps).map { AppRef(id: $0, name: apps.name($0) ?? $0) }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// A set may have changed since the task was planned.
    func set(of task: PlannedTask) -> AppSet? { settings.sets.first { $0.id == task.set } }

    /// Square Away shows the icon the user has chosen for it.
    func icon(_ id: String) -> NSImage { id == AppsKeeper.own ? AppImages.icon(settings.icon) : apps.icon(id) }

    private func perform(_ task: PlannedTask) {
        play(.rule)
        if task.action == .arrange { return arrange(isRule: true) }
        if task.action == .open, let display = task.display { return open(task, on: display) }
        let set = set(of: task)
        if let set, task.action == .open { return open(set, isRule: true) }
        if let set, task.action == .close { return close(set) }
        perform(task.action, set?.apps ?? task.apps, pages: set?.pages ?? task.pages ?? [])
    }

    func perform(_ action: AppAction, _ list: [AppRef], pages: [PageRef] = []) {
        switch action {
        case .hide: report(hidden: apps.hide(only: Set(list.map(\.id))))
        case .hideOthers: report(hidden: apps.hide(except: Set(list.map(\.id)).union(settings.untouched)))
        case .arrange: arrange()
        case .open: Task { report(await open(list, pages)) }
        case .close, .closeOthers:
            Task {
                let targets = apps.targets(action, list)
                let web = pages.isEmpty ? Browsers.Outcome() : await Browsers.close(pages)
                if targets.isEmpty { return report(closed: web, isAll: list.isEmpty && pages.isEmpty) }
                let result = await apps.close(targets)
                if !result.waiting.isEmpty { notices.show(L("Waiting for your answer: %@", Fmt.list(result.waiting)), isTrouble: true) } else if web.refused.isEmpty { notices.show(L("Closed apps: %ld. The Mac sighed with relief", result.done)) } else { report(closed: web, isAll: false) }
            }
        }
    }

    /// What was opened, and what could not be. "programs": those the files have opened in.
    private struct Opened { var files = 0, apps = 0, pages = 0, missing: [String] = [], programs: Set<String> = [] }

    /// Files first: they start their programs themselves, and without an empty window.
    private func open(_ list: [AppRef], _ pages: [PageRef], _ files: [FileRef] = [], inFront: Bool = true) async -> Opened {
        let found = await Files.open(files, inFront: inFront)
        let started = await apps.open(list.filter { !found.apps.contains($0.id) })
        let web = pages.isEmpty ? Browsers.Outcome() : await Browsers.open(pages)
        return Opened(files: found.done, apps: started.done, pages: web.done, missing: found.missing + started.missing + web.refused, programs: found.apps)
    }

    private func report(_ opened: Opened) {
        guard opened.missing.isEmpty else { return notices.show(L("Could not open: %@", Fmt.list(opened.missing)), isTrouble: true) }
        let parts = [(opened.files, L("Opened files: %ld", opened.files)), (opened.apps, L("Opened apps: %ld", opened.apps)), (opened.pages, L("Opened pages: %ld", opened.pages))].filter { $0.0 > 0 }.map(\.1)
        if !parts.isEmpty { notices.show(parts.joined(separator: ". ")) }
    }

    private func report(closed web: Browsers.Outcome, isAll: Bool) {
        if !web.refused.isEmpty {
            notices.show(L("No permission to close tabs: %@", Fmt.list(web.refused)), isTrouble: true)
        } else if web.done > 0 {
            notices.show(L("Closed tabs: %ld", web.done))
        } else {
            notices.show(isAll ? L("No apps are open. Silence") : L("There is nothing to close"))
        }
    }

    // MARK: Sets

    /// All programs of the set are open.
    func isWhole(_ set: AppSet) -> Bool { !set.apps.isEmpty && set.apps.allSatisfy { apps.open.contains($0.id) } }

    /// A page or a file may have been closed while the programs have stayed open.
    func canOpen(_ set: AppSet) -> Bool { !isWhole(set) || !set.pages.isEmpty || !set.files.isEmpty }
    func canClose(_ set: AppSet) -> Bool { !set.pages.isEmpty || set.apps.contains { apps.open.contains($0.id) } }

    /// "isRule": nobody has pressed anything, so nothing comes to the front.
    func open(_ set: AppSet, isRule: Bool = false) {
        opened.insert(set.id)
        Task { report(await open(set.apps, set.pages, set.files, inFront: !isRule)) }
    }

    func close(_ set: AppSet) {
        opened.remove(set.id)
        perform(.close, set.apps, pages: set.pages)
    }

    /// What a click on a set and its keys do.
    func press(_ set: AppSet) {
        switch set.deed {
        case .toggle: Task { await isOpen(set) ? close(set) : open(set) }
        case .open: open(set)
        case .close: close(set)
        case .alone: leave(only: set)
        }
    }

    /// Whether the next click closes the set.
    private func isOpen(_ set: AppSet) async -> Bool {
        guard set.apps.isEmpty ? !set.pages.isEmpty : isWhole(set) else { return false }
        // The program of a file may be open with something else: only what was opened here is closed.
        if !set.files.isEmpty { return opened.contains(set.id) }
        return set.apps.isEmpty ? await Browsers.areOpen(set.pages) ?? opened.contains(set.id) : true
    }

    /// The open programs that have nothing to do with the set.
    func others(than set: AppSet) -> [AppRef] { apps.targets(.closeOthers, set.apps + set.files.compactMap { $0.app?.ref }) }

    /// Only this set stays: the others close, and what is missing opens.
    func leave(only set: AppSet) {
        opened.insert(set.id)
        Task {
            let others = others(than: set)
            let closed = others.isEmpty ? (done: 0, waiting: []) : await apps.close(others)
            let result = await open(set.apps, set.pages, set.files)
            if !result.missing.isEmpty {
                report(result)
            } else if !closed.waiting.isEmpty {
                notices.show(L("Waiting for your answer: %@", Fmt.list(closed.waiting)), isTrouble: true)
            } else if closed.done > 0 {
                notices.show(L("Closed apps: %ld. The Mac sighed with relief", closed.done))
            }
        }
    }

    // MARK: Hiding

    /// "me": the window of Square Away goes away too, when it was not a button in it that was pressed.
    func hideAll(me: Bool = false) {
        report(hidden: apps.hide(except: settings.untouched))
        if me, !DryRun.isOn, !settings.untouched.contains(AppsKeeper.own), NSApp.windows.contains(where: { $0.isVisible && $0.styleMask.contains(.titled) }) { NSApp.hide(nil) }
    }

    /// Everything that is hidden, whoever has hidden it.
    func bringBack() {
        // The sound comes back too.
        if switcher.isAway { return switcher.back() }
        Task {
            if NSApp.isHidden { NSApp.unhideWithoutActivation() }
            await apps.bringBack()
        }
    }

    private func report(hidden count: Int) {
        notices.show(count == 0 ? L("There is nothing to hide") : L("Hidden apps: %ld. Easier to breathe", count))
    }

    /// Away with what is on the screen, or everything back.
    func swap() { switcher.toggle(settings.swap, sets: settings.sets) }

    /// The two programs of a pair change places.
    func press(_ pair: AppPair) {
        pairs.press(pair) { [notices] app in notices.show(L("Could not open: %@", app.name), isTrouble: true) }
    }

    /// The first pair has a key from the beginning, unless the key belongs to something else already.
    func addPair() {
        let pair = AppPair()
        settings.pairs.append(pair)
        if settings.pairs.count == 1, !settings.keys.values.contains(HotKeys.pair) { setKey(HotKeys.pair, for: pair.id.uuidString) }
    }

    // MARK: Keys

    /// The key a command or a pair has as long as nobody chooses another one.
    func standardKey(_ name: String) -> UInt32? {
        HotKeys.Command(rawValue: name)?.standard ?? (settings.pairs.first?.id.uuidString == name ? HotKeys.pair : nil)
    }

    func setKey(_ key: UInt32?, for name: String) {
        if let key, !mayTake(key, for: name) { return }
        settings.setKey(key, for: name)
    }

    /// What macOS keeps for itself stays with it. From everything else of Square Away the key is taken, and a plate says from what.
    func mayTake(_ key: UInt32, for name: String) -> Bool {
        let combo = KeyCombo(key, settings.keyStart)
        guard !HotKeys.isTaken(combo) else {
            notices.show(L("macOS keeps %@ for itself. Choose another key", combo.text), isTrouble: true)
            return false
        }
        if let owner = settings.keys.first(where: { $0.key != name && $0.value == key })?.key { notices.show(L("%1$@ was taken: “%2$@”. Now it works here", combo.text, title(ofKey: owner))) }
        return true
    }

    private func title(ofKey name: String) -> String {
        if let command = HotKeys.Command(rawValue: name) { return command.title }
        if let set = settings.sets.first(where: { $0.id.uuidString == name }) { return set.name }
        let apps = settings.pairs.first { $0.id.uuidString == name }.map { [$0.first, $0.second].compactMap { $0?.name } } ?? []
        return apps.isEmpty ? L("Two apps") : Fmt.list(apps)
    }

    /// Another beginning for all shortcuts at once: macOS may keep some of the new ones for itself.
    func setStart(_ start: KeyStart) {
        guard start != settings.keyStart else { return }
        settings.keyStart = start
        let taken = settings.keys.values.map { KeyCombo($0, start) }.filter(HotKeys.system().contains)
        if !taken.isEmpty { notices.show(L("macOS keeps %@ for itself. Choose another key", Fmt.list(taken.map(\.text).sorted())), isTrouble: true) }
    }

    /// The beginning or the key of a command is not as it was on the first day.
    var areKeysChanged: Bool { settings.keyStart != .standard || HotKeys.Command.allCases.contains { settings.keys[$0.rawValue] != $0.standard } }

    /// The beginning and the four commands as they were on the first day.
    func resetKeys() {
        setStart(.standard)
        let commands = HotKeys.Command.allCases
        for command in commands { settings.setKey(nil, for: command.rawValue) }
        for command in commands { setKey(command.standard, for: command.rawValue) }
    }

    // MARK: Sounds

    func play(_ event: SoundEvent) { if settings.playsSounds, let sound = settings.sounds[event] { Sounds.play(sound) } }

    // MARK: Windows

    /// "layout": from now on this one. A rule has a sound of its own.
    func arrange(_ layout: WindowLayout? = nil, isRule: Bool = false) {
        if let layout, settings.layout != layout { settings.layout = layout }
        reach(isQuiet: isRule) { [self] in await windows.arrange(settings.windowOptions) }
    }

    /// All these programs, one after another.
    func takeTour(_ apps: [AppRef]) {
        guard tour.stop == nil else { return }
        Task {
            var isOpen = DryRun.isOn || windows.access != .none
            if !isOpen { isOpen = await windows.checkAccess() != .none }
            guard isOpen else {
                waiting = { [weak self] in self?.takeTour(apps) }
                return show(.windows)
            }
            await tour.go(apps) { [settings] in settings.windowOptions }
        }
    }

    func undoArranging() { reach { [self] in await windows.undo() } }

    func rememberLayout() {
        Task {
            let layout = await windows.remember(L("Layout %ld", (settings.layouts.compactMap { Int($0.name.split(separator: " ").last ?? "") }.max() ?? 0) + 1))
            guard !layout.windows.isEmpty else { return notices.show(L("There are no open windows")) }
            settings.layouts.insert(layout, at: 0)
        }
    }

    func restore(_ layout: SavedLayout) { reach { [self] in await windows.restore(layout, takesFullScreen: settings.takesFullScreen) } }

    /// A display was connected or taken away: the newest layout made with the same displays suits, and the programs with a display of their own go there.
    /// Nobody is asked about anything.
    func displaysChanged() async {
        defer { cinema.displaysChanged() }
        let displays = WorkArea.all().map(\.frame)
        if displays.count < displayCount { displayLeft = Date() }
        displayCount = displays.count
        guard windows.access != .none else { return }
        var done = 0
        if settings.restoresLayouts, let layout = settings.layouts.first(where: { $0.displays.count == displays.count && $0.displays.allSatisfy(displays.contains) }) {
            done += await windows.restore(layout)?.done ?? 0
        }
        if displays.count > 1, !settings.homes.isEmpty { done += await windows.send(homes(), as: settings.arrival, settings.windowOptions)?.done ?? 0 }
        if done > 0 { play(.arranged) }
    }

    // MARK: Displays

    /// The programs with a display of their own. Nil: all of them.
    private func homes(_ app: String? = nil) -> [(load: WindowKeeper.Load, to: DisplayTarget)] {
        settings.homes.filter { app == nil || $0.id == app }.map { (.programs([$0.id]), $0.display) }
    }

    /// A program has been opened: as soon as it has a window, it goes to its display.
    private func sendHome(_ app: String) {
        let homes = homes(app)
        guard !homes.isEmpty, windows.access != .none, NSScreen.screens.count > 1 else { return }
        Task { if await windows.window(of: [app], within: 15) != nil { _ = await windows.send(homes, as: settings.arrival, settings.windowOptions) } }
    }

    /// From now on a program lives on this display, and it goes there at once. Nil: nowhere in particular.
    func setHome(_ apps: [AppRef], _ display: DisplayTarget?) {
        let ids = Set(apps.map(\.id))
        guard let display else { return settings.homes.removeAll { ids.contains($0.id) } }
        for app in apps {
            if let index = settings.homes.firstIndex(where: { $0.id == app.id }) { settings.homes[index].display = display } else { settings.homes.append(AppHome(app: app, display: display)) }
        }
        if windows.access != .none, display.find(Display.all()) != nil { send([(.programs(ids), display)]) }
    }

    func send(_ loads: [(load: WindowKeeper.Load, to: DisplayTarget)]) {
        reach(page: .displays) { [self] in await windows.send(loads, as: settings.arrival, settings.windowOptions) }
    }

    /// What stands on one display goes to the other, and the other way round.
    func swapDisplays() {
        let displays = Display.all()
        guard displays.count > 1 else { return notices.show(L("There is only one display")) }
        send(displays.map { display in (.everything(from: display.id), Display.next(after: display.id, displays)?.target ?? .own) })
    }

    /// The window in front goes to the next display.
    func moveFront() {
        let displays = Display.all()
        guard displays.count > 1 else { return notices.show(L("There is only one display")) }
        guard let window = windows.front, let next = Display.next(after: displays[WorkArea.home(of: window.frame, displays.map(\.area))].id, displays) else { return }
        send([(.window(window.id), next.target)])
    }

    /// What a rule opens and shows on a display. Pages get a window of their own where the browser knows how.
    private func open(_ task: PlannedTask, on target: DisplayTarget) {
        let set = set(of: task), list = set?.apps ?? task.apps, pages = set?.pages ?? task.pages ?? [], files = set?.files ?? []
        if let set { opened.insert(set.id) }
        Task {
            let displays = Display.all()
            // Without the display everything opens where it likes.
            guard displays.count > 1, target.find(displays) != nil else { return report(await open(list, pages, files, inFront: false)) }
            var loads: [WindowKeeper.Load] = [], front: [String] = []
            let before = apps.open
            var result = await open(list, [], files, inFront: false)
            for app in list {
                // One that is open without a window opens a new one.
                if await windows.window(of: [app.id], within: before.contains(app.id) ? 1 : 12) == nil { await apps.bringForward(app.id) }
                if await windows.window(of: [app.id], within: 5) != nil { loads.append(.programs([app.id])) }
            }
            for app in result.programs { if let window = await windows.window(of: [app], within: 5) { loads.append(.window(window.id)) } }
            if let id = kept[task.id], !pages.isEmpty, Date().timeIntervalSince(displayLeft) < 900, let window = ScreenWindow.everywhere().first(where: { $0.id == id }) {
                loads.append(.window(id))
                result.pages = pages.count
                if let app = NSRunningApplication(processIdentifier: window.pid)?.bundleIdentifier { front.append(app) }
            } else if !pages.isEmpty {
                let web = await Browsers.openApart(pages)
                (result.pages, result.missing) = (web.outcome.done, result.missing + web.outcome.refused)
                for page in web.shown {
                    let new = page.isApart ? await windows.window(of: [page.browser], besides: page.before, within: page.before.isEmpty ? 15 : 5) : nil
                    if page.isApart, let new { kept[task.id] = new.id }
                    var window = new
                    if window == nil { window = await windows.window(of: [page.browser], within: 10) }
                    if let window { loads.append(.window(window.id)) }
                    front.append(page.browser)
                }
            }
            // Something has just happened on the Mac, and this is the answer: it is to be seen. By the clock nothing comes to the front.
            if task.event != nil { for app in front.reversed() { await apps.bringForward(app) } }
            report(result)
            guard !loads.isEmpty else { return }
            // Another rule may be moving windows just now.
            for _ in 0..<50 where windows.isBusy { try? await Task.sleep(nanoseconds: 200_000_000) }
            reach(page: .displays, isQuiet: true) { [self] in await windows.send(loads.map { ($0, target) }, as: settings.arrival, settings.windowOptions) }
        }
    }

    // MARK: Reaching the windows

    /// Without a way to the windows the page says what is missing, and the request waits for it.
    private func reach(page: Page = .windows, isQuiet: Bool = false, _ body: @escaping () async -> WindowKeeper.Outcome?) {
        guard !windows.isBusy else { return }
        Task { [self] in
            var isOpen = DryRun.isOn || windows.access != .none
            if !isOpen { isOpen = await windows.checkAccess() != .none }
            if isOpen, let outcome = await body() {
                if outcome.done > 0, !isQuiet { play(.arranged) }
                // Nobody is asked because of a rule.
                return report(outcome, isAsked: !isQuiet && windows.ask(about: outcome.fullScreen) { [weak self] in self?.reach(page: page, body) })
            }
            waiting = { [weak self] in self?.reach(page: page, isQuiet: isQuiet, body) }
            show(page)
        }
    }

    private func windowsAreReady() {
        let next = waiting
        waiting = nil
        if let next { next() } else { notices.show(L("Done. Windows listen to me now")) }
    }

    /// "isAsked": macOS is asking about the windows in full screen just now.
    private func report(_ outcome: WindowKeeper.Outcome, isAsked: Bool) {
        let whole = Fmt.list(outcome.fullScreen.map { apps.name($0) ?? $0 }), stubborn = Fmt.list(outcome.stubborn.map { apps.name($0) ?? $0 })
        let parts = [
            outcome.done > 0 || !stubborn.isEmpty ? L("Windows in their places: %ld. Beautiful", outcome.done) : whole.isEmpty ? L("There are no open windows") : nil,
            stubborn.isEmpty ? nil : L("Would not go: %@", stubborn),
            outcome.isOutOfReach ? L("The display to the left of the Mac or above it needs full access") : nil,
            whole.isEmpty ? nil : isAsked ? L("In full screen: %@. Say yes to macOS, and they stand with the others", whole) : L("Still in full screen: %@", whole),
        ].compactMap { $0 }
        notices.show(parts.joined(separator: ". "), isTrouble: !stubborn.isEmpty || !whole.isEmpty || outcome.isOutOfReach)
    }
}
