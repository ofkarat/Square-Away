// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// Looks for everything that belongs to a program. Only exact identifiers and names count: a file is rather left lying than
/// taken from another program.
struct TraceFinder: Sendable {
    private struct Place { let folder: URL; let kind: Trace.Kind; var byName = true }

    let traits: AppTraits
    /// All other programs on this Mac.
    let others: [AppTraits]
    /// The home folder and the root of the disk; the tests have their own.
    var home = FileManager.default.homeDirectoryForCurrentUser
    var root = URL(fileURLWithPath: "/", isDirectory: true)
    var hasFullAccess = false

    init(_ traits: AppTraits, others: [AppTraits]) {
        var own = traits
        // A part that lies in several programs of one company belongs to none of them alone.
        let shared = Set(others.flatMap(\.ids))
        own.ids = own.ids.filter { $0 == own.id || !shared.contains($0) }
        self.traits = own
        self.others = others
    }

    private var foreign: Set<String> { Set(others.flatMap(\.ids)).subtracting([traits.id]) }

    /// The folders where programs keep their things, one after another.
    private var places: [Place] {
        let own = home.appendingPathComponent("Library"), common = root.appendingPathComponent("Library")
        func inside(_ folder: URL, _ names: [(String, Trace.Kind, Bool)]) -> [Place] { names.map { Place(folder: folder.appendingPathComponent($0.0), kind: $0.1, byName: $0.2) } }
        return inside(own, [
            ("Preferences", .settings, true), ("Preferences/ByHost", .settings, false), ("SyncedPreferences", .settings, false),
            ("Application Support", .data, true), ("Application Scripts", .data, false), ("Autosave Information", .data, false),
            ("Application Support/com.apple.sharedfilelist/com.apple.LSSharedFileList.ApplicationRecentDocuments", .settings, false),
            ("Caches", .cache, true), ("Caches/com.apple.helpd/Generated", .cache, false), ("HTTPStorages", .cache, true), ("WebKit", .cache, true), ("Cookies", .cache, false), ("Saved Application State", .cache, false),
            ("Logs", .logs, true), ("LaunchAgents", .background, false), ("Internet Plug-Ins", .background, false), ("Input Methods", .background, false), ("QuickLook", .background, false), ("Services", .background, false),
        ]) + inside(common, [
            ("Application Support", .data, true), ("Preferences", .settings, false), ("Caches", .cache, true), ("Logs", .logs, true),
            ("LaunchAgents", .background, false), ("LaunchDaemons", .background, false), ("PrivilegedHelperTools", .background, false),
        ])
    }

    func find() -> [Trace] {
        var found: [Trace] = [Trace(url: traits.url, kind: .program)]
        var seen: Set<String> = [traits.url.path]
        func add(_ url: URL, _ kind: Trace.Kind, isGuarded: Bool = false, isGuess: Bool = false) {
            guard seen.insert(url.path).inserted else { return }
            found.append(Trace(url: url, kind: kind, isGuarded: isGuarded || Self.isClosed(url), isGuess: isGuess))
        }
        let foreign = foreign
        for place in places {
            for item in Self.items(place.folder) {
                let name = item.lastPathComponent
                if traits.owns(file: name, others: foreign) {
                    add(item, place.kind)
                } else if place.byName, isNamed(name) {
                    add(item, place.kind)
                } else if place.byName, traits.resembles(name), !others.contains(where: { $0.isNamed(name) || $0.resembles(name) || $0.owns(file: name, others: []) }) {
                    add(item, place.kind, isGuess: true)
                } else if place.byName, let vendor = traits.vendor, name.lowercased() == vendor || Self.isVendor(name, of: traits) {
                    // One level deeper: "Google/Chrome". What else is in the folder of the company is not touched.
                    for inner in Self.items(item) where isNamed(inner.lastPathComponent) || isNamed(name + " " + inner.lastPathComponent) || traits.owns(file: inner.lastPathComponent, others: foreign) { add(inner, place.kind) }
                } else if place.kind == .background, item.pathExtension == "plist", runs(item) {
                    add(item, .background)
                }
            }
        }
        reports { add($0, $1) }
        for item in Self.items(home.appendingPathComponent("Library/Containers")) where traits.owns(file: item.lastPathComponent, others: foreign) { add(item, .data, isGuarded: !hasFullAccess) }
        for item in Self.items(home.appendingPathComponent("Library/Group Containers")) where traits.groups.contains(item.lastPathComponent) || isGroup(item.lastPathComponent, foreign) {
            add(item, .data, isGuarded: !hasFullAccess)
        }
        for item in Self.items(home.appendingPathComponent("Library/Application Scripts")) where traits.groups.contains(item.lastPathComponent) || isGroup(item.lastPathComponent, foreign) { add(item, .data) }
        return found.map(checked).sorted { ($0.kind.rawValue, $0.url.path) < ($1.kind.rawValue, $1.url.path) }
    }

    /// "Name", "Name.plist", "Name.log" and the folder of the program that installs its updates.
    private func isNamed(_ file: String) -> Bool {
        if traits.isNamed(file) { return true }
        let name = file as NSString
        if ["plist", "log", "txt"].contains(name.pathExtension.lowercased()), traits.isNamed(name.deletingPathExtension) { return true }
        return file.lowercased().hasSuffix("-updater") && traits.isNamed(String(file.dropLast(8)))
    }

    private static func isVendor(_ folder: String, of traits: AppTraits) -> Bool {
        // "Google Chrome" is made by "Google": the folder is the first word of the name.
        traits.names.contains { $0.hasPrefix(folder.lowercased() + " ") }
    }

    /// A common folder named after this program: "group.com.example.app" or "ABCDE12345.com.example.app".
    private func isGroup(_ name: String, _ foreign: Set<String>) -> Bool {
        guard let dot = name.firstIndex(of: ".") else { return false }
        let start = name[..<dot], rest = String(name[name.index(after: dot)...])
        guard start == "group" || start.count == 10 && start.allSatisfy({ $0.isUppercase || $0.isNumber }) else { return false }
        return traits.owns(file: rest, others: foreign)
    }

    /// A task of macOS that starts something inside the program.
    private func runs(_ task: URL) -> Bool {
        guard let list = NSDictionary(contentsOf: task) else { return false }
        let lines = [list["Program"] as? String].compactMap { $0 } + (list["ProgramArguments"] as? [String] ?? [])
        return lines.contains { $0.hasPrefix(traits.url.path + "/") }
    }

    /// What macOS has written down when the program crashed or hung: "IINA-2026-12-01-101500.ips".
    private func reports(_ add: (URL, Trace.Kind) -> Void) {
        for folder in [home.appendingPathComponent("Library/Logs/DiagnosticReports"), root.appendingPathComponent("Library/Logs/DiagnosticReports"), home.appendingPathComponent("Library/Application Support/CrashReporter")] {
            for item in Self.items(folder) {
                let name = item.lastPathComponent
                guard let end = name.firstIndex(where: { $0 == "_" }) ?? name.range(of: "-20")?.lowerBound, traits.isNamed(String(name[..<end])) else { continue }
                add(item, .logs)
            }
        }
    }

    /// The size, and whether other programs need it.
    private func checked(_ trace: Trace) -> Trace {
        var trace = trace
        if !trace.isGuarded { trace.size = Self.size(of: trace.url) }
        let name = trace.url.lastPathComponent
        if trace.kind != .program { trace.users = others.filter { $0.groups.contains(name) || $0.isNamed(name) || $0.id == traits.id }.map(\.name).sorted() }
        return trace
    }

    // MARK: Files

    static func items(_ folder: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0 != ".DS_Store" && $0 != ".localized" }.map { folder.appendingPathComponent($0) }
    }

    /// macOS guards the folder: it does not even let me see what is inside.
    private static func isClosed(_ url: URL) -> Bool {
        guard let folder = opendir(url.path) else { return errno == EPERM }
        closedir(folder)
        return false
    }

    /// How much room a file or a folder takes on the disk.
    static func size(of url: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .isRegularFileKey]
        func own(_ url: URL) -> Int64 { Int64((try? url.resourceValues(forKeys: keys))?.totalFileAllocatedSize ?? 0) }
        guard let inside = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys), options: [], errorHandler: { _, _ in true }) else { return own(url) }
        var size = own(url)
        for case let file as URL in inside { size += own(file) }
        return size
    }

    /// Full Disk Access: only then macOS lets me read this file. The attempt makes no question appear.
    static var hasFullAccess: Bool {
        let file = open("/Library/Application Support/com.apple.TCC/TCC.db", O_RDONLY)
        guard file >= 0 else { return false }
        close(file)
        return true
    }
}
