// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit
import Combine
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let settings = Settings(defaults: AppPaths.defaults)
    private(set) lazy var keeper = Housekeeper(settings: settings, defaults: AppPaths.defaults)
    private lazy var updates = UpdateController(defaults: AppPaths.defaults)
    private lazy var places = WindowPlaces(defaults: AppPaths.defaults)
    private lazy var plates = Plates(settings: settings)
    private lazy var panel: PanelController = PanelController { [unowned self] in
        PanelView(settings: settings, keeper: keeper, openWindow: { [weak self] page in
            self?.panel.close()
            self?.showWindow(page)
        }, close: { [weak self] in self?.panel.close() })
    }
    private lazy var statusItem: StatusItemController = StatusItemController(settings: settings, panel: panel, openWindow: { [weak self] in self?.showWindow(nil) }, openSettings: { [weak self] in self?.showWindow(.settings) })
    private let navigation = Navigation()
    private(set) var window: NSWindow?
    private var subscriptions: Set<AnyCancellable> = []
    private var systemLook: NSKeyValueObservation?
    private var updateSheet: NSWindow?
    private var displays = NSScreen.screens.map(\.frame)
    /// How many there were when they had settled the last time.
    private var displayCount = NSScreen.screens.count
    private var hasOtherDisplays = false
    private var settling: Task<Void, Never>?
    private var power: Power?

    // MARK: Launch

    func applicationDidFinishLaunching(_ notification: Notification) {
        let event = NSAppleEventManager.shared().currentAppleEvent
        if ApplicationsMover.offerIfNeeded() {
            NSApp.terminate(nil)
            return
        }
        connect()
        DispatchQueue.global(qos: .utility).async { EventLog.shared.tidy() }
        DockIcon.show(settings.icon)
        NSApp.mainMenu = makeMenu()
        statusItem.update()
        updateKeys()
        keeper.planner.look()
        takeBackLoginItem()
        // At login the window comes back only when it was open the last time.
        let isLogin = LoginItem.opened(by: event) || DryRun.opensAtLogin
        if !isLogin { showWindow(nil) } else if settings.isWindowOpen { showWindow(nil, quietly: true) }
        updates.schedule()
        leaveDock()
        if isLogin { keeper.planner.happened(.login) }
    }

    /// Up to version 3.1 the first launch turned "Open at login" on by itself. Only the user does that now, so it is taken back once.
    private func takeBackLoginItem() {
        guard AppPaths.defaults.bool(forKey: "loginItemIsSet") else { return }
        AppPaths.defaults.removeObject(forKey: "loginItemIsSet")
        if LoginItem.isOn { LoginItem.set(false) }
    }

    private func connect() {
        keeper.show = { [weak self] in self?.showWindow($0) }
        // Under a sheet the window stays where it is: the sheet would go off the screen with it.
        keeper.windows.own = { [weak self] in
            guard let window = self?.window, window.isVisible, !window.isMiniaturized, window.isOnActiveSpace, window.attachedSheet == nil else { return nil }
            return window
        }
        panel.onChange = { [weak self] in
            guard let self else { return }
            self.statusItem.item?.button?.highlight(self.panel.isShown)
            if !self.panel.isShown { self.tidy() }
        }
        systemLook = NSApp.observe(\.effectiveAppearance, options: .initial) { [weak self] app, _ in
            MainActor.assumeIsolated {
                let isDark = app.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                if self?.settings.isSystemDark != isDark { self?.settings.isSystemDark = isDark }
            }
        }
        updates.onFound = { [weak self] byHand in self?.offerUpdate(byHand: byHand) }
        updates.mayReplace = { [weak self] in self?.isIdle ?? false }
        updates.onInstalled = { [weak self] in
            self?.closeUpdate()
            Relaunch.afterQuit(Bundle.main.bundleURL)
            NSApp.terminate(nil)
        }

        // Values arrive before they are stored, so the reaction waits for the next turn of the run loop.
        func react<P: Publisher>(to publisher: P, _ action: @escaping @MainActor (AppDelegate) -> Void) where P.Failure == Never {
            publisher.receive(on: DispatchQueue.main)
                .sink { [weak self] _ in MainActor.assumeIsolated { if let self { action(self) } } }
                .store(in: &subscriptions)
        }
        react(to: settings.$language.dropFirst()) { $0.languageChanged() }
        react(to: settings.$icon.dropFirst()) { DockIcon.show($0.settings.icon) }
        react(to: settings.$showsInMenuBar.dropFirst()) { me in
            me.statusItem.update()
            me.leaveDock()
        }
        react(to: settings.$usesHotKeys.dropFirst()) { $0.updateKeys() }
        react(to: settings.$keyStart.dropFirst()) { $0.updateKeys() }
        react(to: settings.$keys.dropFirst()) { $0.updateKeys() }
        react(to: settings.$sets.dropFirst()) { $0.updateKeys() }
        react(to: settings.$pairs.dropFirst()) { $0.updateKeys() }
        react(to: settings.$film) { $0.keeper.cinema.target = $0.settings.film }
        react(to: navigation.$page) { $0.window?.title = $0.navigation.page.title }
        react(to: keeper.planner.$upcoming) { $0.askBeforeClosing() }
        react(to: keeper.folders.$outcome.dropFirst()) { $0.foldersAreDone() }
        react(to: keeper.tour.$stop.map { $0 != nil }.removeDuplicates().dropFirst()) { $0.tourHasChanged() }
        react(to: keeper.tour.$report.dropFirst()) { $0.tourIsDone() }
        react(to: keeper.remover.$phase.dropFirst()) { $0.removalIsDone() }
        power = Power { [weak self] in self?.keeper.planner.happened($0 ? .pluggedIn : .onBattery) }

        let center = NotificationCenter.default
        func observe(_ center: NotificationCenter, _ name: Notification.Name, _ action: @escaping @MainActor (AppDelegate) -> Void) {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if let self { action(self) } }
            }
        }
        observe(center, .NSSystemClockDidChange) { $0.keeper.planner.look() }
        observe(center, .NSSystemTimeZoneDidChange) { me in
            NSTimeZone.resetSystemTimeZone()
            me.keeper.planner.look()
        }
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification) { me in
            me.keeper.planner.look()
            me.keeper.planner.happened(.woke)
            me.updates.schedule()
        }
        // The 12/24-hour clock, the region or the language of the system.
        observe(center, NSLocale.currentLocaleDidChangeNotification) { me in
            Loc.apply(me.settings.language)
            me.languageChanged()
        }
        // The Dock and the resolution are among it too.
        observe(center, NSApplication.didChangeScreenParametersNotification) { $0.displaysChanged() }
        observe(DistributedNotificationCenter.default(), SingleInstance.showRequest) { $0.showWindow(nil) }
    }

    /// Nothing is being done that an update or the panel would interrupt.
    private var isIdle: Bool { !keeper.folders.isBusy && !keeper.windows.isBusy && !keeper.remover.isBusy && keeper.tour.stop == nil }

    /// macOS tells about a new display several times and moves the windows itself: I wait until it is done.
    /// It tells about the Dock in the same way, and then the windows stay where they are.
    private func displaysChanged() {
        if let window, window.isVisible, !window.isMiniaturized { places.place(window) }
        places.displaysChanged()
        let now = NSScreen.screens.map(\.frame)
        if now != displays { hasOtherDisplays = true }
        displays = now
        settling?.cancel()
        guard hasOtherDisplays else { return }
        settling = Task {
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard !Task.isCancelled else { return }
            hasOtherDisplays = false
            let before = displayCount
            displayCount = NSScreen.screens.count
            await keeper.displaysChanged()
            // The rules come last, so that nothing takes away what they have opened.
            if displayCount != before { keeper.planner.happened(displayCount > before ? .displayAdded : .displayRemoved) }
        }
    }

    private func languageChanged() {
        NSApp.mainMenu = makeMenu()
        window?.title = navigation.page.title
        WindowFactory.turn(window)
        settings.objectWillChange.send()
    }

    private func makeMenu() -> NSMenu {
        MainMenu.make(target: self, about: #selector(showAbout), settings: #selector(showSettings), support: #selector(showSupport))
    }

    // MARK: Window

    /// "quietly": macOS opens the app at login, and the user may be busy with something else already.
    private func showWindow(_ page: Page?, quietly: Bool = false) {
        // A new window begins with the programs.
        if let page { navigation.page = page } else if window == nil { navigation.page = .apps }
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        if window == nil {
            let new = WindowFactory.main(MainView(settings: settings, navigation: navigation, updates: updates, keeper: keeper))
            new.title = navigation.page.title
            new.delegate = self
            window = new
        }
        guard let window else { return }
        settings.isWindowOpen = true
        let isBack = enterDock()
        if !window.isVisible, !window.isMiniaturized { places.place(window) }
        if quietly {
            window.orderFront(nil)
        } else {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate()
            // An app that has just come back to the Dock gets its menus only with the second call.
            if isBack { DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { NSApp.activate() } }
        }
        // No field is being edited until the user chooses one.
        DispatchQueue.main.async { if window.attachedSheet == nil { window.makeFirstResponder(nil) } }
        offerUpdate(byHand: false)
    }

    /// Whether the icon has just come back.
    private func enterDock() -> Bool {
        guard NSApp.activationPolicy() != .regular else { return false }
        NSApp.setActivationPolicy(.regular)
        DockIcon.show(settings.icon)
        return true
    }

    /// No window is open: the icon leaves the Dock, unless the user keeps it there. The app goes on in the menu bar.
    private func leaveDock() {
        // The next window may be on its way already.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [self] in
            guard !panel.isShown, NSApp.activationPolicy() == .regular, !DockIcon.isNeeded(hasWindow: window != nil, showsInMenuBar: settings.showsInMenuBar, closing: settings.closing) else { return }
            NSApp.setActivationPolicy(.accessory)
            // macOS puts everything of the app away with the icon, but the plates must stay.
            plates.stay()
            sayWhereItIs()
        }
    }

    /// Only the first time the icon leaves the Dock, so that nobody thinks the app is gone, and never over another plate.
    private func sayWhereItIs() {
        guard !settings.hasSaidWhereItIs, !plates.isShown else { return }
        settings.hasSaidWhereItIs = true
        plates.show(.report, for: 5, ReportPlate(title: L("I am up here, in the menu bar")) { [weak self] in self?.plates.hide(.report) })
    }

    @objc private func showSettings() { showWindow(.settings) }
    @objc private func showAbout() { showWindow(.about) }
    @objc private func showSupport() { showWindow(.support) }

    /// The red button and Command-W: what comes after them is the choice of the user.
    /// Quitting begins right here, as with Command-Q. Begun from the main queue it would hold up everything it has to wait for.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        settings.isWindowOpen = false
        guard settings.closing == .quit else { return true }
        NSApp.terminate(nil)
        return false
    }

    /// The window is built anew the next time: a closed one takes neither memory nor time.
    func windowWillClose(_ notification: Notification) {
        guard let old = notification.object as? NSWindow, old === window else { return }
        window = nil
        DispatchQueue.main.async { [self] in
            old.contentViewController = nil
            keeper.choice.begin()
            keeper.remover.back()
            keeper.windows.stopAdding()
            tidy()
        }
    }

    /// Nothing is open: what was needed only for drawing goes back to macOS.
    private func tidy() {
        guard window == nil, !panel.isShown else { return }
        AppImages.forget()
        keeper.apps.forgetIcons()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { malloc_zone_pressure_relief(nil, 0) }
        leaveDock()
    }

    /// An open sheet must not hold up a restart of the Mac.
    func windowWillBeginSheet(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        DispatchQueue.main.async { window.attachedSheet?.preventsApplicationTerminationWhenModal = false }
    }

    /// A new version found meanwhile waited for this.
    func windowDidEndSheet(_ notification: Notification) {
        DispatchQueue.main.async { [self] in offerUpdate(byHand: false) }
    }

    func windowDidMove(_ notification: Notification) { if let window { places.remember(window) } }
    func windowDidResize(_ notification: Notification) { if let window { places.remember(window) } }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // At login macOS may ask twice: for the login item and for the last session.
        if !LoginItem.opened(by: NSAppleEventManager.shared().currentAppleEvent) { showWindow(nil) }
        return false
    }

    /// Finder must not stay closed, so what has been begun is finished first.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard keeper.folders.isBusy || keeper.remover.isBusy else { return .terminateNow }
        keeper.folders.cancel()
        Task {
            while keeper.folders.isBusy || keeper.remover.isBusy { try? await Task.sleep(nanoseconds: 100_000_000) }
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    // MARK: Keys

    private func updateKeys() {
        guard settings.usesHotKeys else { return HotKeys.set([]) }
        var entries: [HotKeys.Entry] = []
        for command in HotKeys.Command.allCases {
            guard let keys = settings.combo(command.rawValue) else { continue }
            entries.append(.init(keys: keys) { [keeper] in
                switch command {
                case .hide: keeper.hideAll(me: true)
                case .bringBack: keeper.bringBack()
                case .arrange: keeper.arrange()
                case .move: keeper.moveFront()
                case .swap: keeper.swap()
                }
            })
        }
        for set in settings.sets {
            guard let keys = settings.combo(set.id.uuidString) else { continue }
            entries.append(.init(keys: keys) { [keeper] in if let set = keeper.settings.sets.first(where: { $0.id == set.id }) { keeper.press(set) } })
        }
        for pair in settings.pairs where pair.isWhole {
            guard let keys = settings.combo(pair.id.uuidString) else { continue }
            entries.append(.init(keys: keys) { [keeper] in keeper.press(pair) })
        }
        HotKeys.set(entries)
    }

    // MARK: Plates

    private func askBeforeClosing() {
        guard let task = keeper.planner.upcoming else { return plates.hide(.question) }
        plates.show(.question, ClosingPlate(task: task, title: PlanTab.title(task, keeper), planner: keeper.planner))
    }

    private func foldersAreDone() {
        guard let outcome = keeper.folders.outcome else { return }
        let isGood = outcome.isGood
        keeper.notices.show(FoldersBar.text(outcome), isTrouble: outcome.isTrouble)
        guard outcome != .stopped else { return }
        tell(isGood ? L("The folders are in order") : L("The folders are as they were"), FoldersBar.text(outcome), isGood ? .tidied : nil, .folders)
    }

    private func tourHasChanged() {
        guard keeper.tour.stop != nil else { return plates.hide(.tour) }
        plates.show(.tour, TourPlate(tour: keeper.tour, icon: keeper.icon))
    }

    private func tourIsDone() {
        guard let report = keeper.tour.report else { return }
        let text = [L("Windows in their places: %ld. Beautiful", report.done), report.missed.isEmpty ? nil : L("Nothing to arrange: %@", Fmt.list(report.missed))].compactMap { $0 }.joined(separator: ". ")
        keeper.notices.show(text, isTrouble: report.done == 0)
        tell(L("The windows are in their places"), text, .arranged, .windows)
    }

    private func removalIsDone() {
        guard case .done(let report) = keeper.remover.phase else { return }
        tell(report.isWhole ? L("%@ is gone. As if it had never been here", report.app.name) : L("Done"),
             L("In the Trash: %1$ld, %2$@. Empty it yourself when you are sure. Until then everything can be put back.", report.count, Fmt.size(report.size)), .removed, .removal)
    }

    private func tell(_ title: String, _ text: String, _ event: SoundEvent?, _ page: Page) {
        if let event { keeper.play(event) }
        guard settings.tellsWhenDone else { return }
        plates.show(.report, for: 8, ReportPlate(title: title, text: text) { [weak self] in
            self?.plates.hide(.report)
            self?.showWindow(page)
        })
    }

    // MARK: Updates

    /// Shows the new version in the open window. By itself only once for every version, and never in the middle of something.
    private func offerUpdate(byHand: Bool) {
        guard updates.found != nil, byHand || updates.isFresh, isIdle, updateSheet == nil else { return }
        guard let window, window.isVisible, !window.isMiniaturized, window.attachedSheet == nil else { return }
        updates.prepareOffer()
        let later = { [weak self] in
            self?.updates.postpone()
            self?.closeUpdate()
        }
        let sheet = WindowFactory.sheet(Themed(settings: settings) { [updates, icon = settings.icon] in UpdateView(updates: updates, icon: icon, close: later) })
        updateSheet = sheet
        window.beginSheet(sheet)
    }

    private func closeUpdate() {
        guard let sheet = updateSheet else { return }
        updates.cancelInstalling()
        updateSheet = nil
        sheet.sheetParent?.endSheet(sheet)
    }
}
