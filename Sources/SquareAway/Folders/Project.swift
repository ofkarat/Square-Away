// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// A folder under version control. A project is known by the hidden ".git" in it, the same way Git itself knows it.
enum Project {
    private static let stray = ".DS_Store"

    static func isHere(_ folder: String) -> Bool { FolderWalk.exists(FolderWalk.join(folder, ".git")) }

    /// The nearest of the folders above that is a project.
    static func around(_ folder: String) -> String? {
        var above = (folder as NSString).deletingLastPathComponent
        while above.count > 1 {
            if isHere(above) { return above }
            above = (above as NSString).deletingLastPathComponent
        }
        return nil
    }

    /// Every ".DS_Store" in a project and in the projects inside it. Where such files are kept on purpose, all of them stay.
    static func strays(in project: String) -> [String] {
        var files: [String] = [], inner: [String] = [], waiting = [project]
        while let folder = waiting.popLast() {
            if folder != project, isHere(folder) { inner.append(folder); continue }
            let file = FolderWalk.join(folder, stray)
            if FolderWalk.exists(file) { files.append(file) }
            waiting += (FolderWalk.folders(in: folder) ?? []).map { FolderWalk.join(folder, $0) }
        }
        if !files.isEmpty, isKept(project) { files = [] }
        return files + inner.flatMap(strays)
    }

    /// The list of the files Git looks after names one of them: here they are kept on purpose.
    static func isKept(_ project: String) -> Bool {
        var home = FolderWalk.join(project, ".git")
        // In a linked copy or a submodule ".git" is a note that says where the real folder is.
        if let note = try? String(contentsOfFile: home, encoding: .utf8), note.hasPrefix("gitdir:") {
            let place = note.dropFirst(7).trimmingCharacters(in: .whitespacesAndNewlines)
            home = place.hasPrefix("/") ? place : FolderWalk.join(project, place)
        }
        guard let list = try? Data(contentsOf: URL(fileURLWithPath: FolderWalk.join(home, "index"))) else { return false }
        return list.range(of: Data(stray.utf8)) != nil
    }
}
