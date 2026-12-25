// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// Which folders get which view. Finder shows neither hidden folders nor the inside of packages, so nothing goes there.
struct FolderWalk {
    /// The view of some folders inside one folder: they share one file.
    struct Step: Equatable {
        let folder: String
        var names: [String]
        /// Nil: their groups are taken away.
        let view: FolderView?
    }

    var view: FolderView
    var rules: [FolderRule] = []
    /// Places macOS guards with a question of its own, the own files of programs and the like.
    var skipped: Set<String> = []
    /// Projects under version control are tidied too. Otherwise nothing in them is, and not even their own folder has groups.
    var projects = true
    /// A folder that Finder shows as one file.
    var isPackage: (String) -> Bool = { _ in false }

    /// What Windows keeps for itself on a disk.
    private static let foreign: Set<String> = ["$RECYCLE.BIN", "System Volume Information"]

    /// The rule of the folder itself or of the nearest one above it.
    func view(for path: String) -> FolderView {
        rules.filter { path == $0.path || path.hasPrefix($0.path.hasSuffix("/") ? $0.path : $0.path + "/") }
            .max { $0.path.count < $1.path.count }?.view ?? view
    }

    /// Goes through everything under the folders, once even when they lie in one another. "visit" gets what one folder needs and says
    /// whether to go on. "project" hears where a project is and whether it is spared: then it is not entered. All of them are when they are
    /// switched off, and always those that keep files of Finder on purpose.
    func walk(_ tops: [String], project: (_ folder: String, _ isSpared: Bool) -> Void = { _, _ in }, visit: ([Step]) -> Bool) {
        var seen: Set<FileID> = []
        /// Nil: it is no project.
        func isSpared(_ folder: String) -> Bool? { Project.isHere(folder) ? !projects || Project.isKept(folder) : nil }
        for top in tops {
            let isChosen = rules.contains { $0.path == top }, around = isChosen ? Project.around(top) : nil
            if let around {
                if isSpared(around) == true { continue }
                project(around, false)
            }
            // A disk or the home folder may be a project itself, for example of somebody who keeps the settings in Git.
            var waiting = [(folder: top, isSpared: isChosen ? isSpared(top) : nil)]
            while let (folder, spared) = waiting.popLast() {
                guard let id = FileID(folder), seen.insert(id).inserted, let names = Self.folders(in: folder) else { continue }
                if let spared { project(folder, spared) }
                let inside = spared == true ? [] : names.filter { name in
                    let path = Self.join(folder, name)
                    return !name.hasPrefix(".") && !Self.foreign.contains(name) && !skipped.contains(path) && !isPackage(path)
                        && FileID(path)?.device == id.device
                }
                var steps: [Step] = []
                func add(_ name: String, _ view: FolderView?) {
                    if let index = steps.firstIndex(where: { $0.folder == folder && $0.view == view }) { steps[index].names.append(name) } else { steps.append(Step(folder: folder, names: [name], view: view)) }
                }
                if folder == top {
                    // The view of a folder is kept by the one above it. Where Finder may not write there, as with the home folder and with disks,
                    // the folder keeps its view itself.
                    let above = (folder as NSString).deletingLastPathComponent
                    if FileID(above)?.device == id.device, access(above, W_OK) == 0 {
                        steps.append(Step(folder: above, names: [(folder as NSString).lastPathComponent], view: view(for: folder)))
                    } else if spared != true { add(".", view(for: folder)) }
                }
                var next: [(folder: String, isSpared: Bool?)] = []
                for name in inside {
                    let path = Self.join(folder, name), spared = isSpared(path)
                    // A spared project has groups only when somebody has chosen a view for this very folder.
                    add(name, spared == true && !rules.contains { $0.path == path } ? nil : view(for: path))
                    next.append((path, spared))
                }
                guard visit(steps) else { return }
                waiting += next.sorted { $0.folder > $1.folder }
            }
        }
    }

    /// Whether something is at the path; a link counts as itself.
    static func exists(_ path: String) -> Bool { FileID(path) != nil }

    static func join(_ folder: String, _ name: String) -> String { folder.hasSuffix("/") ? folder + name : folder + "/" + name }

    private struct FileID: Hashable {
        let device: Int64, number: UInt64

        /// Nil when there is nothing at the path. A link is not followed.
        init?(_ path: String) {
            var info = stat()
            guard lstat(path, &info) == 0 else { return nil }
            device = Int64(info.st_dev)
            number = UInt64(info.st_ino)
        }
    }

    /// The names of the folders in a folder, without links; nil when it cannot be read.
    static func folders(in path: String) -> [String]? {
        guard let stream = opendir(path) else { return nil }
        defer { closedir(stream) }
        var names: [String] = []
        while let entry = readdir(stream) {
            guard entry.pointee.d_type == UInt8(DT_DIR) else { continue }
            let name = withUnsafePointer(to: &entry.pointee.d_name) { $0.withMemoryRebound(to: CChar.self, capacity: 1024) { String(cString: $0) } }
            if name != ".", name != ".." { names.append(name) }
        }
        return names
    }
}
