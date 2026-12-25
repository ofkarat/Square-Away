// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit
import UniformTypeIdentifiers

/// A document, a script or anything else that a double click opens.
struct FileRef: Codable, Equatable, Identifiable {
    var id = UUID()
    /// Where it was when it was chosen.
    var path: String
    /// Finds the file after it was moved or renamed.
    var bookmark: Data?

    init(_ url: URL) {
        path = url.path
        bookmark = try? url.bookmarkData()
    }

    /// Where the file is now. Nil: it is gone.
    var url: URL? {
        if FolderWalk.exists(path) { return URL(fileURLWithPath: path) }
        var isStale = false
        guard let bookmark, let url = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting], bookmarkDataIsStale: &isStale), !Trash.holds(url) else { return nil }
        return url
    }

    var name: String { FileManager.default.displayName(atPath: url?.path ?? path) }
    var icon: NSImage { NSWorkspace.shared.icon(forFile: url?.path ?? path) }

    /// The program that opens it.
    var app: InstalledApp? {
        guard let place = url.flatMap(NSWorkspace.shared.urlForApplication(toOpen:)), let id = Bundle(url: place)?.bundleIdentifier else { return nil }
        return InstalledApp(id: id, name: AppTraits.shown(place), url: place)
    }
}

/// Opens files like a double click does, each with the program macOS has for it.
enum Files {
    struct Outcome: Equatable, Sendable {
        var done = 0
        /// The programs that have opened them.
        var apps: Set<String> = []
        /// Files that are gone or that no program opens.
        var missing: [String] = []
    }

    /// "inFront": the first one comes to the front, because that is where the work goes on.
    @MainActor
    static func open(_ files: [FileRef], inFront: Bool) async -> Outcome {
        guard !files.isEmpty else { return Outcome() }
        let running = await Task.detached { files.contains(where: isScript) ? arguments() : [] }.value
        var outcome = Outcome(), isFirst = inFront
        for file in files {
            guard let url = file.url, let app = file.app else { outcome.missing.append(file.name); continue }
            // A script that is at work already would only get in its own way.
            if !DryRun.isOn, !isScript(file) || !running.contains(url.path) {
                let how = NSWorkspace.OpenConfiguration()
                how.activates = isFirst
                guard (try? await NSWorkspace.shared.open(url, configuration: how)) != nil else { outcome.missing.append(file.name); continue }
                isFirst = false
            }
            outcome.done += 1
            outcome.apps.insert(app.id)
        }
        journal(J("Opened files: %ld", outcome.done))
        return outcome
    }

    /// Whether the file runs in Terminal in place of being shown.
    static func isScript(_ file: FileRef) -> Bool {
        guard let url = file.url else { return false }
        if ["command", "tool"].contains(url.pathExtension.lowercased()) { return true }
        return (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType == .unixExecutable
    }

    /// What the programs of the user were started with. A script is always among it, after the shell that runs it.
    static func arguments() -> Set<String> {
        var names = [CTL_KERN, KERN_PROC, KERN_PROC_UID, Int32(bitPattern: getuid())], size = 0
        guard sysctl(&names, 4, nil, &size, nil, 0) == 0 else { return [] }
        // A few programs more may have been started since.
        var list = [kinfo_proc](repeating: kinfo_proc(), count: size / MemoryLayout<kinfo_proc>.stride + 16)
        size = list.count * MemoryLayout<kinfo_proc>.stride
        guard sysctl(&names, 4, &list, &size, nil, 0) == 0 else { return [] }
        var most: Int32 = 0, mostSize = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.argmax", &most, &mostSize, nil, 0) == 0 else { return [] }
        var text = [UInt8](repeating: 0, count: Int(most))
        return list.prefix(size / MemoryLayout<kinfo_proc>.stride).reduce(into: []) { all, process in
            var names = [CTL_KERN, KERN_PROCARGS2, process.kp_proc.p_pid], size = text.count
            if sysctl(&names, 3, &text, &size, nil, 0) == 0 { all.formUnion(arguments(in: text.prefix(size))) }
        }
    }

    /// The number of the arguments, the path of the program, some zeros, and then the arguments one after another.
    static func arguments(in text: ArraySlice<UInt8>) -> [String] {
        guard text.count > 4 else { return [] }
        let count = text.prefix(4).reversed().reduce(0) { $0 << 8 | Int($1) }, rest = text.dropFirst(4)
        let program = rest.prefix { $0 != 0 }, list = rest.dropFirst(program.count).drop { $0 == 0 }
        return list.split(separator: 0, maxSplits: max(0, count), omittingEmptySubsequences: false).prefix(max(0, count)).map { String(decoding: $0, as: UTF8.self) }
    }
}
