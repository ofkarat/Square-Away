// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit

/// Windows of other programs are moved by Apple's own app Shortcuts: its actions may do that with any window, so macOS neither
/// asks nor warns. The user adds one shortcut, once, and Square Away runs it. Only places and sizes go back and forth.
enum WindowShortcut {
    static let name = "Square Away"
    /// The answer begins with it. A shortcut of another version has to be added anew.
    static let version = 1

    struct Step: Encodable, Equatable {
        enum Deed: String, Encodable { case move, size }

        /// The place of the window, counted from the front.
        let n: Int
        /// Where the shortcut has seen it. A window that is somewhere else by now is left alone.
        let at: String
        let what: Deed
        let x, y, w, h: Int

        init(n: Int, at: String, what: Deed, _ frame: CGRect) {
            (self.n, self.at, self.what) = (n, at, what)
            (x, y, w, h) = (Int(frame.minX), Int(frame.minY), Int(frame.width), Int(frame.height))
        }
    }

    private static let tool = "/usr/bin/shortcuts"
    private static var folder: URL { FileManager.default.temporaryDirectory.appendingPathComponent("Square Away", isDirectory: true) }

    // MARK: Running

    /// Does the steps and tells where all windows stand then, from the front to the back. Nil: there is no such shortcut.
    static func run(_ steps: [Step]) -> [String]? {
        let place = folder.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let question = place.appendingPathComponent("question.txt"), answer = place.appendingPathComponent("answer.txt")
        defer { try? FileManager.default.removeItem(at: place) }
        do {
            try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
            try JSONEncoder().encode(["do": steps]).write(to: question)
        } catch { return nil }
        for _ in 0..<2 {
            let result = CommandLineTool.run(tool, ["run", name, "--input-path", question.path, "--output-path", answer.path, "--output-type", "public.plain-text"], patience: 15)
            guard result.status == 0 else { return nil }
            // The very first time macOS may answer with nothing at all.
            if let text = try? String(contentsOf: answer, encoding: .utf8), let lines = lines(text) { return lines }
        }
        return nil
    }

    static func lines(_ answer: String) -> [String]? {
        let lines = answer.split(whereSeparator: \.isNewline).map(String.init)
        return lines.first == "\(name) \(version)" ? Array(lines.dropFirst()) : nil
    }

    // MARK: Adding

    /// The app Shortcuts, as it is called on this Mac.
    static var app: String { AppTraits.shown(URL(fileURLWithPath: "/System/Applications/Shortcuts.app")) }

    /// Shortcuts takes only signed files, so macOS signs this one for its own user, on the spot. Then Shortcuts shows it with a button to add it.
    static func offer() -> Bool {
        let plain = folder.appendingPathComponent("plain.shortcut"), signed = folder.appendingPathComponent(name + ".shortcut")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try ShortcutRecipe.windows().write(to: plain)
        } catch { return false }
        defer { try? FileManager.default.removeItem(at: plain) }
        for mode in ["people-who-know-me", "anyone"] {
            try? FileManager.default.removeItem(at: signed)
            let result = CommandLineTool.run(tool, ["sign", "--mode", mode, "--input", plain.path, "--output", signed.path], patience: 60)
            if result.status == 0, FileManager.default.fileExists(atPath: signed.path) { return NSWorkspace.shared.open(signed) }
            journal(J("macOS did not sign the shortcut: %@", result.output.trimmingCharacters(in: .whitespacesAndNewlines)))
        }
        return false
    }

    /// Nothing of the exchange stays on the disk.
    static func tidy() { try? FileManager.default.removeItem(at: folder) }
}
