// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// The files with the views as they were before the last tidying, and what was added to the list of Git, so that everything can be put back.
struct FolderBackup {
    let folder: URL
    private var index: URL { folder.appendingPathComponent("Index.txt") }
    private var list: URL { folder.appendingPathComponent("Git.json") }

    init(folder: URL = AppPaths.folderBackup) { self.folder = folder }

    var exists: Bool { FileManager.default.fileExists(atPath: index.path) }
    var date: Date? { (try? FileManager.default.attributesOfItem(atPath: index.path))?[.modificationDate] as? Date }

    func remove() { try? FileManager.default.removeItem(at: folder) }

    /// Begins an empty copy in place of the last one.
    func begin() throws -> Writer {
        remove()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: index.path, contents: nil)
        return Writer(folder: folder, index: try FileHandle(forWritingTo: index))
    }

    func add(_ addition: GitList.Addition) throws { try JSONEncoder().encode(addition).write(to: list) }

    final class Writer {
        private let folder: URL
        private let index: FileHandle
        private var number = 0

        init(folder: URL, index: FileHandle) {
            self.folder = folder
            self.index = index
        }

        /// The copy of a file, or the note that there was none. On one disk the copy takes no room.
        func add(_ file: String) throws {
            number += 1
            let isThere = FileManager.default.fileExists(atPath: file)
            if isThere { try FileManager.default.copyItem(atPath: file, toPath: folder.appendingPathComponent(String(number)).path) }
            // A path may hold any sign but the zero.
            index.write(Data("\(isThere ? number : 0)\t\(file)\0".utf8))
        }

        func finish() { try? index.close() }
    }

    /// Puts every file back; the number of folders.
    func restore(progress: (Double) -> Void) -> Int {
        guard let data = try? Data(contentsOf: index) else { return 0 }
        if let addition = (try? Data(contentsOf: list)).flatMap({ try? JSONDecoder().decode(GitList.Addition.self, from: $0) }) { GitList.takeBack(addition) }
        let fm = FileManager.default, lines = data.split(separator: 0)
        var done = 0
        for (place, line) in lines.enumerated() {
            let parts = String(decoding: line, as: UTF8.self).split(separator: "\t", maxSplits: 1).map(String.init)
            guard parts.count == 2, let number = Int(parts[0]) else { continue }
            let file = URL(fileURLWithPath: parts[1])
            if number == 0 {
                if (try? fm.removeItem(at: file)) != nil { done += 1 }
            } else if let old = try? Data(contentsOf: folder.appendingPathComponent(parts[0])), (try? old.write(to: file, options: .atomic)) != nil {
                done += 1
            }
            if place % 50 == 0 { progress(Double(place) / Double(max(1, lines.count))) }
        }
        return done
    }
}
