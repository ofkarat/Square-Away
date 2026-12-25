// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// Programs made with Electron keep their data under the name from their own description, and it may differ from the name in Finder.
enum ElectronApp {
    static func names(_ app: URL) -> [String] {
        let resources = app.appendingPathComponent("Contents/Resources")
        let package = file("package.json", in: resources.appendingPathComponent("app.asar")) ?? (try? Data(contentsOf: resources.appendingPathComponent("app/package.json")))
        let description = package.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
        let updates = (try? String(contentsOf: resources.appendingPathComponent("app-update.yml"), encoding: .utf8)) ?? ""
        let key = "updaterCacheDirName:"
        let updater = updates.split(whereSeparator: \.isNewline).first { $0.hasPrefix(key) }.map { $0.dropFirst(key.count).trimmingCharacters(in: CharacterSet(charactersIn: " '\"")) }
        return [description?["productName"] as? String ?? description?["name"] as? String, updater].compactMap { $0 }
    }

    /// A file from the archive all parts of such a program are packed in: four numbers, the list of the files, then the files themselves.
    static func file(_ name: String, in archive: URL) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: archive) else { return nil }
        defer { try? handle.close() }
        guard let start = try? handle.read(upToCount: 16), start.count == 16 else { return nil }
        let numbers = start.withUnsafeBytes { bytes in (0..<4).map { Int(UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: $0 * 4, as: UInt32.self))) } }
        guard numbers[0] == 4, (2..<64_000_000).contains(numbers[3]), let list = try? handle.read(upToCount: numbers[3]),
              let files = (try? JSONSerialization.jsonObject(with: list) as? [String: Any])?["files"] as? [String: Any],
              let entry = files[name] as? [String: Any], let size = entry["size"] as? Int, (1..<4_000_000).contains(size),
              let offset = (entry["offset"] as? String).flatMap(UInt64.init), (try? handle.seek(toOffset: UInt64(8 + numbers[1]) + offset)) != nil else { return nil }
        return try? handle.read(upToCount: size)
    }
}
