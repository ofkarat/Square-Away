// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// The list of the files that Git overlooks on this Mac. Git itself is never started: without Apple's tools macOS would show
/// a window about installing them.
struct GitList {
    /// What was added, so that it can be taken back.
    struct Addition: Codable, Equatable, Sendable {
        let file: String
        let text: String
        /// The file and these folders were not there before.
        let isNew: Bool
        let folders: [String]
    }

    enum Failure: Error { case unreachable }

    static let line = ".DS_Store", comment = "# Files of Finder, added by Square Away"
    let file: String

    /// Git reads both files with its settings, and the last word counts. Without one it looks into a list of its own.
    init(home: String = NSHomeDirectory()) {
        let named = ["/.config/git/config", "/.gitconfig"].compactMap { place in
            FileManager.default.contents(atPath: home + place).flatMap { Self.excludesFile(in: String(decoding: $0, as: UTF8.self)) }
        }.last
        file = named.map { $0.hasPrefix("~/") ? home + $0.dropFirst() : $0 } ?? home + "/.config/git/ignore"
    }

    /// The value of "core.excludesFile" in a file with settings.
    static func excludesFile(in text: String) -> String? {
        var isCore = false, value: String?
        for line in text.replacingOccurrences(of: "\\\n", with: "").split(whereSeparator: \.isNewline) {
            var line = line.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("["), let end = line.firstIndex(of: "]") {
                isCore = line[line.index(after: line.startIndex)..<end].trimmingCharacters(in: .whitespaces).lowercased() == "core"
                line = line[line.index(after: end)...].trimmingCharacters(in: .whitespaces)
            }
            guard isCore, let equals = line.firstIndex(of: "="), line[..<equals].trimmingCharacters(in: .whitespaces).lowercased() == "excludesfile" else { continue }
            value = Self.value(line[line.index(after: equals)...])
        }
        return value
    }

    /// Without quotes, and without the comment after it.
    private static func value(_ raw: Substring) -> String {
        var value = "", isQuoted = false, isEscaped = false
        for sign in raw {
            if isEscaped { value.append(sign); isEscaped = false } else if sign == "\\" { isEscaped = true } else if sign == "\"" { isQuoted.toggle() } else if !isQuoted, sign == "#" || sign == ";" { break } else { value.append(sign) }
        }
        return value.trimmingCharacters(in: .whitespaces)
    }

    /// Nil: the line is there already. Everything else in the file stays as it is.
    func add() throws -> Addition? {
        let files = FileManager.default
        guard file.hasPrefix("/") else { throw Failure.unreachable }
        let isThere = files.fileExists(atPath: file)
        guard let old = isThere ? files.contents(atPath: file) : Data() else { throw Failure.unreachable }
        if String(decoding: old, as: UTF8.self).split(whereSeparator: \.isNewline).contains(where: { $0.trimmingCharacters(in: .whitespaces) == Self.line }) { return nil }
        var folders: [String] = [], folder = (file as NSString).deletingLastPathComponent
        while !files.fileExists(atPath: folder) {
            folders.insert(folder, at: 0)
            folder = (folder as NSString).deletingLastPathComponent
        }
        if let last = folders.last { try files.createDirectory(atPath: last, withIntermediateDirectories: true) }
        let text = (old.isEmpty || old.last == 10 ? "" : "\n") + Self.comment + "\n" + Self.line + "\n"
        let addition = Addition(file: file, text: text, isNew: !isThere, folders: folders)
        do {
            if isThere {
                // The file may be a link: what it leads to is changed, not the link.
                let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: file))
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf: Data(text.utf8))
            } else { try Data(text.utf8).write(to: URL(fileURLWithPath: file)) }
        } catch {
            for folder in folders.reversed() { rmdir(folder) }
            throw error
        }
        return addition
    }

    /// Takes the line back. If the user has changed it meanwhile, it stays.
    static func takeBack(_ addition: Addition) {
        let place = URL(fileURLWithPath: addition.file)
        guard let old = try? Data(contentsOf: place), let range = old.range(of: Data(addition.text.utf8), options: .backwards) else { return }
        var rest = Data(old[range.upperBound...])
        // Something was written after it: that stays on a line of its own.
        if !rest.isEmpty, addition.text.hasPrefix("\n") { rest.insert(10, at: 0) }
        if addition.isNew, range.lowerBound == 0, rest.isEmpty {
            try? FileManager.default.removeItem(at: place)
            for folder in addition.folders.reversed() { rmdir(folder) }
        } else if let handle = try? FileHandle(forWritingTo: place) {
            defer { try? handle.close() }
            guard (try? handle.truncate(atOffset: UInt64(range.lowerBound))) != nil else { return }
            try? handle.write(contentsOf: rest)
        }
    }
}
