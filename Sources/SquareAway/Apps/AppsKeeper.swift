// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit

/// A program on this Mac.
struct InstalledApp: Identifiable, Equatable {
    let id: String
    let name: String
    let url: URL
    var ref: AppRef { AppRef(id: id, name: name) }
}

/// Opens, hides and closes programs, always the way the user would: nothing is ever forced.
@MainActor
final class AppsKeeper: ObservableObject {
    @Published private(set) var installed: [InstalledApp] = []
    /// The programs with a place in the Dock, open now, and those of them that are hidden.
    @Published private(set) var open: Set<String> = []
    @Published private(set) var hidden: Set<String> = []
    /// Something is hidden, Finder included.
    @Published private(set) var canBringBack = false
    /// A program has been opened or closed.
    var onEvent: (RuleEvent.Kind, String) -> Void = { _, _ in }

    private var observers: [NSObjectProtocol] = []
    private var icons: [String: NSImage] = [:]
    private var smallIcons: [String: NSImage] = [:]
    /// What I have hidden the last time, from the front to the back.
    private var putAway: [NSRunningApplication] = []
    nonisolated static let own = Bundle.main.bundleIdentifier ?? "com.ofkarat.squareaway"
    nonisolated static let finder = "com.apple.finder"

    init() {
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification, NSWorkspace.didHideApplicationNotification, NSWorkspace.didUnhideApplicationNotification] {
            observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let id = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
                MainActor.assumeIsolated {
                    self?.lookAtOpen()
                    guard let id else { return }
                    if name == NSWorkspace.didLaunchApplicationNotification { self?.tell(.opened, id) } else if name == NSWorkspace.didTerminateApplicationNotification { self?.tell(.quit, id) }
                }
            })
        }
        lookAtOpen()
    }

    /// A browser that is asked for one more window starts once more for a moment. While another copy is at work, that is neither opening nor quitting.
    private func tell(_ kind: RuleEvent.Kind, _ id: String) {
        let copies = NSRunningApplication.runningApplications(withBundleIdentifier: id).filter { !$0.isTerminated }.count
        if copies <= (kind == .opened ? 1 : 0) { onEvent(kind, id) }
    }

    // MARK: Looking

    private static var programs: [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !$0.isTerminated && $0.bundleIdentifier != nil }
    }

    func lookAtOpen() {
        let programs = Self.programs.filter { $0.bundleIdentifier != Self.own && $0.bundleIdentifier != Self.finder }
        let now = Set(programs.compactMap(\.bundleIdentifier)), away = Set(programs.filter(\.isHidden).compactMap(\.bundleIdentifier))
        if now != open { open = now }
        if away != hidden { hidden = away }
        putAway.removeAll { $0.isTerminated || !$0.isHidden }
        let isAnyHidden = !Self.away.isEmpty
        if canBringBack != isAnyHidden { canBringBack = isAnyHidden }
    }

    private static var away: [NSRunningApplication] { programs.filter { $0.isHidden && $0.bundleIdentifier != own } }

    /// Reads the folders with programs again; takes a moment, so it happens in the background.
    func lookAtInstalled() {
        Task {
            var found = await Task.detached(priority: .userInitiated) { Self.find() }.value
            // A program may be open from anywhere.
            for app in Self.programs {
                guard let id = app.bundleIdentifier, let url = app.bundleURL, id != Self.own, id != Self.finder, !found.contains(where: { $0.id == id }) else { continue }
                found.append(InstalledApp(id: id, name: app.localizedName ?? id, url: url))
            }
            found.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            if found != installed { installed = found }
        }
    }

    nonisolated static func find() -> [InstalledApp] {
        let fm = FileManager.default
        var found: [String: InstalledApp] = [:]
        func look(_ folder: URL, _ depth: Int) {
            for url in (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? [] {
                if url.pathExtension == "app" {
                    guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier, found[id] == nil, id != Bundle.main.bundleIdentifier, id != "com.apple.finder" else { continue }
                    // Programs that live only in the menu bar have nothing to open or to arrange.
                    guard bundle.object(forInfoDictionaryKey: "LSBackgroundOnly") as? Bool != true else { continue }
                    found[id] = InstalledApp(id: id, name: AppTraits.shown(url), url: url)
                } else if depth > 0, (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                    look(url, depth - 1)
                }
            }
        }
        look(URL(fileURLWithPath: "/Applications"), 1)
        look(URL(fileURLWithPath: "/System/Applications"), 1)
        look(fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications"), 1)
        // Safari lives in a place of its own.
        look(URL(fileURLWithPath: "/System/Cryptexes/App/System/Applications"), 0)
        return Array(found.values)
    }

    func icon(_ id: String) -> NSImage {
        if let ready = icons[id] { return ready }
        let image = place(of: id).map { NSWorkspace.shared.icon(forFile: $0.path) } ?? NSWorkspace.shared.icon(for: .application)
        icons[id] = image
        return image
    }

    /// For a list of programs, where the picture is as high as a line.
    func smallIcon(_ id: String) -> NSImage {
        if let ready = smallIcons[id] { return ready }
        let image = icon(id).copy() as? NSImage ?? icon(id)
        image.size = NSSize(width: 18, height: 18)
        smallIcons[id] = image
        return image
    }

    /// Nothing is open: the pictures can be read again when they are needed.
    func forgetIcons() { (icons, smallIcons) = ([:], [:]) }

    // MARK: Doing

    /// The programs an action is about: for "the others" all open ones but the named.
    func targets(_ action: AppAction, _ apps: [AppRef]) -> [AppRef] {
        switch action {
        case .open: return apps.filter { !open.contains($0.id) }
        case .close, .hide: return apps.filter { open.contains($0.id) }
        case .arrange: return []
        case .closeOthers, .hideOthers:
            let kept = Set(apps.map(\.id))
            return Self.programs.compactMap { program in
                guard let id = program.bundleIdentifier, open.contains(id), !kept.contains(id) else { return nil }
                return AppRef(id: id, name: name(id) ?? program.localizedName ?? id)
            }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }

    /// The list is read only for the pages that need it: an open program tells its name itself.
    func name(_ id: String) -> String? { installed.first { $0.id == id }?.name ?? Self.programs.first { $0.bundleIdentifier == id }?.localizedName }

    /// Puts programs out of sight like Command-H does. macOS needs no permission for this. Nil: all of them.
    func hide(only: Set<String>? = nil, except kept: Set<String> = []) -> Int {
        let order = ScreenWindow.all().map(\.pid)
        func depth(_ program: NSRunningApplication) -> Int { order.firstIndex(of: program.processIdentifier) ?? order.count }
        let programs = Self.programs.filter { program in
            guard let id = program.bundleIdentifier, id != Self.own, !program.isHidden, !kept.contains(id) else { return false }
            // Finder is always open: without a window there is nothing of it to hide.
            return (only?.contains(id) ?? true) && (id != Self.finder || depth(program) < order.count)
        }.sorted { depth($0) < depth($1) }
        guard !DryRun.isOn else { return programs.count }
        for program in programs { program.hide() }
        putAway.removeAll { $0.isTerminated || !$0.isHidden || programs.contains($0) }
        putAway = programs + putAway
        journal(J("Hidden programs: %ld", programs.count))
        return programs.count
    }

    /// Shows what is hidden: first what was hidden here, in the order it had, then the rest. Nil: all of it.
    func bringBack(only: Set<String>? = nil) async {
        let programs = Self.away.filter { only?.contains($0.bundleIdentifier ?? "") ?? true }, mine = putAway.filter(programs.contains)
        guard !DryRun.isOn else { return }
        putAway.removeAll(where: programs.contains)
        for program in mine.reversed() + programs.filter({ !mine.contains($0) }) {
            program.unhide()
            // One after another, otherwise macOS mixes up the order.
            try? await Task.sleep(nanoseconds: 40_000_000)
        }
        (mine.first ?? programs.first)?.activate()
        journal(J("Shown programs: %ld", programs.count))
    }

    /// Brings a program to the front, whether it is behind, hidden, minimized or closed: macOS does this for whoever opens a program.
    /// One without a window opens a new one, as it does after a click in the Dock. False: it could not be opened.
    @discardableResult
    func bringForward(_ id: String) async -> Bool {
        guard !DryRun.isOn else { return true }
        let program = Self.programs.first { $0.bundleIdentifier == id }
        guard let url = program?.bundleURL ?? place(of: id) else { return false }
        program?.unhide()
        return await start(url, inFront: true)
    }

    private func start(_ url: URL, inFront: Bool) async -> Bool {
        let how = NSWorkspace.OpenConfiguration()
        how.activates = inFront
        how.addsToRecentItems = false
        return await NSWorkspace.shared.opens(in: url, how)
    }

    /// The programs with windows on this desktop, from the front to the back, Square Away aside.
    var order: [String] {
        let programs = Dictionary(Self.programs.map { ($0.processIdentifier, $0.bundleIdentifier ?? "") }) { one, _ in one }
        return ScreenWindow.all().reduce(into: []) { order, window in
            if let id = programs[window.pid], id != Self.own, !order.contains(id) { order.append(id) }
        }
    }

    /// Where a program is on this Mac, if it is here at all.
    func place(of id: String) -> URL? { installed.first { $0.id == id }?.url ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) }

    /// Opens programs in the background, one after another; those that are not there are named.
    func open(_ apps: [AppRef]) async -> (done: Int, missing: [String]) {
        var done = 0, missing: [String] = []
        for app in targets(.open, apps) {
            guard let url = place(of: app.id) else {
                missing.append(app.name)
                continue
            }
            var isOpen = DryRun.isOn
            if !isOpen { isOpen = await start(url, inFront: false) }
            if isOpen { done += 1 } else { missing.append(app.name) }
        }
        journal(J("Opened programs: %ld", done))
        return (done, missing)
    }

    /// Asks programs to quit like the "Quit" command does. Those that still wait for an answer, usually about an unsaved document, are named.
    func close(_ apps: [AppRef], isQuiet: Bool = false) async -> (done: Int, waiting: [String]) {
        let ids = Set(apps.map(\.id))
        let programs = Self.programs.filter { ids.contains($0.bundleIdentifier ?? "") && $0.bundleIdentifier != Self.own && $0.bundleIdentifier != Self.finder }
        guard !DryRun.isOn else { return (programs.count, []) }
        for program in programs { program.terminate() }
        for _ in 0..<80 where programs.contains(where: { !$0.isTerminated }) { try? await Task.sleep(nanoseconds: 100_000_000) }
        let left = programs.filter { !$0.isTerminated }.map { $0.localizedName ?? $0.bundleIdentifier ?? "?" }
        if !isQuiet { journal(J("Closed programs: %1$ld, still open: %2$ld", programs.count - left.count, left.count)) }
        lookAtOpen()
        return (programs.count - left.count, left)
    }
}
