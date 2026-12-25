// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit

/// Gives all folders one view. First it looks which files have to change, while Finder goes on working;
/// Finder is away only for the short time of writing.
@MainActor
final class FolderKeeper: ObservableObject {
    enum Phase: Equatable {
        case idle
        /// The number of folders seen so far.
        case looking(Int)
        case writing(Double)
        case restoring(Double)
    }

    enum Outcome: Equatable {
        case done(Report)
        case stopped, restored(Int), finderStays, failed(String)

        var isGood: Bool {
            switch self {
            case .done, .restored: return true
            case .stopped, .finderStays, .failed: return false
            }
        }

        var isTrouble: Bool {
            switch self {
            case .done(let report): return report.sparesProjects
            case .stopped, .restored: return false
            case .finderStays, .failed: return true
            }
        }
    }

    struct Report: Equatable, Sendable {
        /// Folders looked through and folders changed.
        var folders = 0, changed = 0
        /// Folders that belong to macOS or to another user.
        var denied = 0
        /// Projects that were left alone, and files taken out of them.
        var spared = 0, strays = 0
        var seconds = 0
        /// The list of Git could not be changed, so the projects were left alone.
        var sparesProjects = false
    }

    @Published private(set) var phase = Phase.idle
    @Published private(set) var outcome: Outcome?
    @Published private(set) var canRestore = FolderBackup().exists
    /// When the folders were tidied the last time. Version 3.0 left only its copy of the old files.
    @Published private(set) var last: Date? { didSet { AppPaths.defaults.set(last, forKey: Self.key) } }
    private static let key = "foldersTidied"

    private let stop = Flag()
    var isBusy: Bool { phase != .idle }

    init() { last = AppPaths.defaults.object(forKey: Self.key) as? Date ?? FolderBackup().date }

    // MARK: Which folders

    /// Going there makes macOS ask about contacts, calendars, mail and the data of other programs.
    static func skipped(home: String = NSHomeDirectory(), includesLibrary: Bool) -> Set<String> {
        guard includesLibrary else { return [home + "/Library"] }
        return Set(["Containers", "Group Containers", "Daemon Containers", "Application Support/AddressBook", "Application Support/CallHistoryDB", "Application Support/com.apple.TCC",
                    "Application Support/Knowledge", "Application Support/FaceTime", "Application Support/MobileSync", "Calendars", "Reminders", "Mail", "Messages", "Safari", "Suggestions",
                    "HomeKit", "IdentityServices", "Biome", "Cookies", "Sharing", "Autosave Information", "Metadata", "Accounts", "Assistant", "PersonalizationPortrait", "Trial",
                    "DoNotDisturb", "Weather", "Shortcuts", "Photos", "Stickers", "Mobile Documents"].map { home + "/Library/" + $0 })
    }

    /// Disks and sticks connected to this Mac that can be written to; no disk images and no Time Machine.
    static func disks() -> [URL] {
        let keys: [URLResourceKey] = [.volumeIsInternalKey, .volumeIsLocalKey, .volumeIsReadOnlyKey, .volumeIsBrowsableKey, .volumeIsRootFileSystemKey]
        return (FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []).filter { url in
            guard let info = try? url.resourceValues(forKeys: Set(keys)), url.path.hasPrefix("/Volumes/") else { return false }
            let isBackup = ["Backups.backupdb", ".com.apple.timemachine.supported", ".timemachine"].contains { FileManager.default.fileExists(atPath: url.appendingPathComponent($0).path) }
            return info.volumeIsInternal != true && info.volumeIsLocal == true && info.volumeIsReadOnly == false && info.volumeIsRootFileSystem != true && !isBackup
        }
    }

    static func tops(_ places: FolderPlaces, home: String = NSHomeDirectory()) -> [String] {
        var tops: [String] = []
        if places.home { tops += [home, "/Users/Shared"] }
        if places.iCloud { tops.append(home + "/Library/Mobile Documents/com~apple~CloudDocs") }
        if places.applications { tops += ["/Applications", home + "/Applications"] }
        if places.disks { tops += disks().map(\.path) }
        return tops.filter { FileManager.default.fileExists(atPath: $0) }
    }

    // MARK: Tidying

    func tidy(_ view: FolderView, places: FolderPlaces, rules: [FolderRule]) {
        // Folders with a view of their own may lie where the walk does not come by; the outer ones go first.
        let tops = Self.tops(places) + rules.map(\.path).filter { FileManager.default.fileExists(atPath: $0) }.sorted { $0.count < $1.count }
        guard !isBusy, !tops.isEmpty else { return }
        var walk = FolderWalk(view: view, rules: rules, skipped: Self.skipped(includesLibrary: places.library), projects: places.projects)
        walk.isPackage = { path in
            // Only a name with an extension can be a package; asking macOS about every folder takes long.
            (path as NSString).lastPathComponent.contains(".") && NSWorkspace.shared.isFilePackage(atPath: path)
        }
        outcome = nil
        stop.isOn = false
        phase = .looking(0)
        journal(J("Folders: tidying began in %@", tops.joined(separator: ", ")))
        let began = Date()
        Task {
            var found = await look(walk, tops)
            guard !stop.isOn else { return finish(.stopped) }
            // Git has to overlook the files before the first of them is written.
            var addition: GitList.Addition?
            if !DryRun.isOn, places.projects, found.hasProjects {
                do {
                    addition = try GitList().add()
                    if let addition { journal(J("Folders: a line was added to the list of Git, %@", addition.file)) }
                } catch {
                    journal(J("Folders: %@", error.localizedDescription))
                    // Without the line the projects are left alone as a whole, and what is in them stays there.
                    walk.projects = false
                    found = await look(walk, tops)
                    guard !stop.isOn else { return finish(.stopped) }
                    found.strays = []
                    found.report.sparesProjects = true
                }
            }
            // With nothing to change Finder may stay where it is.
            let isChange = !found.steps.isEmpty || !found.strays.isEmpty || addition != nil
            if !DryRun.isOn, isChange || !FinderControl.isStandard(view) {
                phase = .writing(0)
                // Finder would write its own copy of the settings over the new ones.
                guard await FinderControl.quit() else {
                    if let addition { GitList.takeBack(addition) }
                    await FinderControl.open()
                    return finish(.finderStays)
                }
                if isChange {
                    do {
                        let written = try await write(found.steps, found.strays, addition)
                        found.report.changed = written.changed
                        found.report.strays = written.strays
                        found.report.denied += written.denied
                    } catch {
                        if let addition { GitList.takeBack(addition) }
                        await FinderControl.open()
                        return finish(.failed(error.localizedDescription))
                    }
                }
                FinderControl.setStandard(view)
                await FinderControl.open()
            }
            found.report.seconds = Int(Date().timeIntervalSince(began).rounded())
            finish(.done(found.report))
        }
    }

    func cancel() { stop.isOn = true }

    func restore() {
        guard !isBusy, canRestore else { return }
        outcome = nil
        phase = .restoring(0)
        Task {
            guard await FinderControl.quit() else {
                await FinderControl.open()
                return finish(.finderStays)
            }
            let report = reporter { .restoring($0) }
            let count = await Task.detached(priority: .userInitiated) {
                let backup = FolderBackup(), count = backup.restore(progress: report)
                backup.remove()
                return count
            }.value
            await FinderControl.open()
            finish(.restored(count))
        }
    }

    func forgetOutcome() { outcome = nil }

    private func finish(_ outcome: Outcome) {
        phase = .idle
        self.outcome = outcome
        canRestore = FolderBackup().exists
        switch outcome {
        case .done: last = Date()
        case .restored: last = nil
        default: break
        }
        switch outcome {
        case .done(let report): journal(J("Folders: %1$ld looked through, %2$ld changed, %3$ld files taken out of projects, %4$ld closed to us, %5$ld s", report.folders, report.changed, report.strays, report.denied, report.seconds))
        case .stopped: journal(J("Folders: stopped"))
        case .restored(let count): journal(J("Folders: put back in %ld places", count))
        case .finderStays: journal(J("Folders: Finder did not quit, nothing was changed"))
        case .failed(let reason): journal(J("Folders: %@", reason))
        }
    }

    // MARK: In the background

    private struct Found: Sendable { var steps: [FolderWalk.Step] = []; var strays: [String] = []; var hasProjects = false; var report = Report() }

    private func look(_ walk: FolderWalk, _ tops: [String]) async -> Found {
        let stop = stop
        let report: @Sendable (Int) -> Void = { [weak self] count in
            Task { @MainActor in if case .looking = self?.phase { self?.phase = .looking(count) } }
        }
        return await Task.detached(priority: .userInitiated) {
            var found = Found(), last = Date()
            walk.walk(tops, project: { project, isSpared in
                if isSpared { found.report.spared += 1 } else { found.hasProjects = true }
                if !walk.projects { found.strays += Project.strays(in: project) }
            }) { steps in
                for step in steps {
                    found.report.folders += step.names.count
                    guard Self.needsChange(step) else { continue }
                    if access(step.folder, W_OK) == 0 { found.steps.append(step) } else { found.report.denied += step.names.count }
                }
                if Date().timeIntervalSince(last) > 0.15 {
                    last = Date()
                    report(found.report.folders)
                }
                return !stop.isOn
            }
            return found
        }.value
    }

    /// Without a copy of the old files nothing is changed.
    private func write(_ steps: [FolderWalk.Step], _ strays: [String], _ addition: GitList.Addition?) async throws -> (changed: Int, strays: Int, denied: Int) {
        let report = reporter { .writing($0) }
        return try await Task.detached(priority: .userInitiated) {
            var changed = 0, removed = 0, denied = 0, last = Date()
            let backup = try FolderBackup().begin()
            defer { backup.finish() }
            if let addition { try FolderBackup().add(addition) }
            for file in strays where (try? Self.remove(file, backup)) != nil { removed += 1 }
            for (place, step) in steps.enumerated() {
                do {
                    if try Self.apply(step, backup) { changed += step.names.count }
                } catch { denied += step.names.count }
                if Date().timeIntervalSince(last) > 0.1 {
                    last = Date()
                    report(Double(place + 1) / Double(steps.count))
                }
            }
            return (changed, removed, denied)
        }.value
    }

    private func reporter(_ phase: @escaping @Sendable (Double) -> Phase) -> @Sendable (Double) -> Void {
        { [weak self] value in Task { @MainActor in if self?.isBusy == true { self?.phase = phase(value) } } }
    }

    nonisolated private static func file(_ step: FolderWalk.Step) -> String { FolderWalk.join(step.folder, ".DS_Store") }

    /// Groups live only in the file ".DS_Store" of the folder above: without one Finder still sorts, but does not group.
    nonisolated static func needsChange(_ step: FolderWalk.Step) -> Bool {
        guard let data = FileManager.default.contents(atPath: file(step)), var store = try? DSStore(data) else { return step.view != nil }
        return store.setView(step.view, for: step.names) || !store.isSound
    }

    nonisolated static func remove(_ file: String, _ backup: FolderBackup.Writer?) throws {
        try backup?.add(file)
        try FileManager.default.removeItem(atPath: file)
    }

    /// The new file is checked before it takes the place of the old one. False: Finder has written the same meanwhile.
    nonisolated static func apply(_ step: FolderWalk.Step, _ backup: FolderBackup.Writer?) throws -> Bool {
        let path = file(step), old = FileManager.default.contents(atPath: path)
        // A file that cannot be read is of no use to Finder either.
        var store = old.flatMap { try? DSStore($0) } ?? DSStore()
        guard store.setView(step.view, for: step.names) || !store.isSound else { return false }
        let new = try store.encoded()
        guard try DSStore(new).records.count == store.records.count else { throw DSStore.Failure.damaged }
        try backup?.add(path)
        try new.write(to: URL(fileURLWithPath: path), options: .atomic)
        return true
    }
}

/// Where the folders are tidied and what is allowed there.
struct FolderPlaces: Codable, Equatable, Sendable {
    var home = true
    var iCloud = true
    var applications = true
    var disks = true
    /// "Library" in the home folder: thousands of folders of programs, which Finder hides.
    var library = false
    /// Projects under version control, down to the deepest folder. Otherwise they have no groups at all, and old files of Finder are taken out.
    var projects = true

    var isEmpty: Bool { !home && !iCloud && !applications && !disks }

    init() {}

    /// Up to version 3.2 a project that was switched off kept the groups of its own folder. The choice means something else now,
    /// so it has a new name and is made anew.
    private enum CodingKeys: String, CodingKey { case home, iCloud, applications, disks, library, projects = "development" }
    private enum OldKeys: String, CodingKey { case createsFiles }

    /// Version 2.0 left folders without a file as they were, so "Library" was on for everybody. Now it is a choice.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self), isOld = try decoder.container(keyedBy: OldKeys.self).contains(.createsFiles)
        func read(_ key: CodingKeys, _ standard: Bool = true) -> Bool { (try? values.decodeIfPresent(Bool.self, forKey: key)) ?? standard }
        (home, iCloud, applications, disks, projects) = (read(.home), read(.iCloud), read(.applications), read(.disks), read(.projects))
        library = !isOld && read(.library, false)
    }
}

/// Set on one thread and read on another.
final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isOn: Bool {
        get { lock.lock(); defer { lock.unlock() }; return value }
        set { lock.lock(); value = newValue; lock.unlock() }
    }
}
