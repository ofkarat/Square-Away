// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit
import CoreServices

/// Takes programs away together with everything they have left on the Mac.
@MainActor
final class Remover: ObservableObject {
    struct Found: Equatable {
        let app: InstalledApp
        var traces: [Trace]
        var chosen: Set<String>

        var picked: [Trace] { traces.filter { chosen.contains($0.id) } }
        var guarded: [Trace] { traces.filter { $0.isGuarded && $0.users.isEmpty } }
    }

    struct Report: Equatable {
        let app: InstalledApp
        /// The program itself has gone too, not only its files.
        var isWhole = true
        var count = 0
        var size: Int64 = 0
        /// What macOS leaves to the user.
        var left: [Trace] = []
    }

    enum Phase: Equatable { case choosing, looking(InstalledApp), found(Found), removing(Found), done(Report) }
    enum Trouble: Equatable { case stillOpen, notRemoved }

    /// What helps to decide which program is not needed.
    struct Facts: Equatable, Sendable { var size: Int64?; var lastUse: Date? }

    @Published private(set) var phase = Phase.choosing
    @Published private(set) var trouble: Trouble?
    @Published private(set) var facts: [String: Facts] = [:]
    private var measuring: Task<Void, Never>?
    private var search: Task<Void, Never>?
    private var known: [URL: AppTraits] = [:]

    var isBusy: Bool { if case .removing = phase { return true } else { return false } }

    /// Programs of macOS itself cannot be removed.
    static func isRemovable(_ app: InstalledApp) -> Bool {
        guard app.id != AppsKeeper.own, app.id != AppsKeeper.finder, !app.url.path.hasPrefix("/System/") else { return false }
        var info = stat()
        return lstat(app.url.path, &info) == 0 && info.st_flags & UInt32(SF_RESTRICTED) == 0
    }

    // MARK: Facts

    /// Works out the sizes one after another while the list is in view.
    func measure(_ apps: [InstalledApp]) {
        measuring?.cancel()
        let missing = apps.filter { facts[$0.id]?.size == nil }
        measuring = Task { [weak self] in
            let dates = await Task.detached(priority: .userInitiated) { Dictionary(missing.map { ($0.id, Self.lastUse($0.url)) }, uniquingKeysWith: { one, _ in one }) }.value
            guard let self, !Task.isCancelled else { return }
            for (id, date) in dates { self.facts[id, default: Facts()].lastUse = date }
            for app in missing {
                let size = await Task.detached(priority: .utility) { TraceFinder.size(of: app.url) }.value
                guard !Task.isCancelled else { return }
                self.facts[app.id, default: Facts()].size = size
            }
        }
    }

    func stopMeasuring() { measuring?.cancel() }

    nonisolated private static func lastUse(_ app: URL) -> Date? {
        guard let item = MDItemCreateWithURL(nil, app as CFURL) else { return nil }
        return MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
    }

    // MARK: Looking

    func look(for app: InstalledApp, among installed: [InstalledApp]) {
        guard !isBusy else { return }
        search?.cancel()
        trouble = nil
        phase = .looking(app)
        let known = known, others = installed.map(\.url).filter { $0 != app.url }
        search = Task {
            let (traces, traits) = await Task.detached(priority: .userInitiated) { () -> ([Trace], [URL: AppTraits]) in
                var traits = known
                for url in others + [app.url] where traits[url] == nil { traits[url] = AppTraits(url) }
                guard let own = traits[app.url] else { return ([Trace(url: app.url, kind: .program, size: TraceFinder.size(of: app.url))], traits) }
                var finder = TraceFinder(own, others: others.compactMap { traits[$0] })
                finder.hasFullAccess = TraceFinder.hasFullAccess
                return (finder.find(), traits)
            }.value
            guard !Task.isCancelled else { return }
            self.known = traits
            journal(J("Removal: %1$ld items found for %2$@", traces.count, app.name))
            phase = .found(Found(app: app, traces: traces, chosen: Set(traces.filter(\.isSure).map(\.id))))
        }
    }

    func choose(_ trace: Trace, _ isOn: Bool) {
        guard case .found(var found) = phase else { return }
        if isOn { found.chosen.insert(trace.id) } else { found.chosen.remove(trace.id) }
        phase = .found(found)
    }

    func back() {
        guard !isBusy else { return }
        search?.cancel()
        trouble = nil
        phase = .choosing
    }

    // MARK: Removing

    func remove() {
        guard case .found(let found) = phase, !found.picked.isEmpty else { return }
        trouble = nil
        phase = .removing(found)
        Task {
            let picked = found.picked, takesProgram = picked.contains { $0.kind == .program }
            guard await Self.quit(found.app.url) else { return stop(found, .stillOpen) }
            if !DryRun.isOn { await Trash.move(picked.map(\.url), main: takesProgram ? found.app.url : nil) }
            let gone = DryRun.isOn ? picked : picked.filter { !Trash.isThere($0.url) }
            // Without the program its settings would be lost for nothing, so this is said at once.
            if gone.isEmpty || takesProgram && !gone.contains(where: { $0.kind == .program }) { return stop(found, .notRemoved) }
            if takesProgram, !DryRun.isOn { await Self.forget(found.app.id, gone) }
            let left = found.guarded + picked.filter { trace in !gone.contains { $0.id == trace.id } }
            journal(J("Removal: %1$@, %2$ld items are in the Trash, %3$ld are left to the user", found.app.name, gone.count, left.count))
            known[found.app.url] = nil
            facts[found.app.id] = nil
            phase = .done(Report(app: found.app, isWhole: takesProgram, count: gone.count, size: gone.compactMap(\.size).reduce(0, +), left: left))
        }
    }

    private func stop(_ found: Found, _ reason: Trouble) {
        var found = found
        found.traces.removeAll { !Trash.isThere($0.url) }
        found.chosen.formIntersection(found.traces.map(\.id))
        trouble = reason
        phase = .found(found)
    }

    /// Asks the program and its parts to quit. False: it is still open, usually with an unsaved document.
    private static func quit(_ app: URL) async -> Bool {
        let running = NSWorkspace.shared.runningApplications.filter { program in
            guard let path = program.bundleURL?.path else { return false }
            return path == app.path || path.hasPrefix(app.path + "/")
        }
        guard !DryRun.isOn else { return true }
        for program in running { program.terminate() }
        for _ in 0..<100 where running.contains(where: { !$0.isTerminated }) { try? await Task.sleep(nanoseconds: 100_000_000) }
        // A part without windows may have no idea how to quit; nothing can be lost in it.
        for program in running where !program.isTerminated && program.activationPolicy != .regular { program.forceTerminate() }
        return !running.contains { !$0.isTerminated && $0.activationPolicy == .regular }
    }

    /// Stops the tasks of the program that macOS still runs, and takes back the permissions it was given.
    nonisolated private static func forget(_ id: String, _ gone: [Trace]) async {
        await Task.detached(priority: .utility) {
            for task in gone where task.kind == .background && task.url.path.hasPrefix(NSHomeDirectory() + "/Library/LaunchAgents/") {
                CommandLineTool.run("/bin/launchctl", ["bootout", "gui/\(getuid())/" + task.url.deletingPathExtension().lastPathComponent])
            }
            CommandLineTool.run("/usr/bin/tccutil", ["reset", "All", id])
        }.value
    }

    /// Shows the files in Finder, already selected.
    static func show(_ traces: [Trace]) { NSWorkspace.shared.activateFileViewerSelecting(traces.map(\.url)) }
}
