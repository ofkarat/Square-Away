// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit

/// Moves files to the Trash. Nothing is ever deleted for good.
enum Trash {
    static func isThere(_ url: URL) -> Bool { FolderWalk.exists(url.path) }
    static func holds(_ url: URL) -> Bool { !Set(url.pathComponents).isDisjoint(with: [".Trash", ".Trashes"]) }

    /// Finder does it: it asks for the password where one is needed and remembers where everything lay, so that "Put Back" works.
    /// When the user does not let me talk to Finder, I move what I can myself. "main", the first of them, is the program:
    /// while it stays where it is, the rest stays with it.
    static func move(_ urls: [URL], main: URL?) async {
        await Task.detached(priority: .userInitiated) {
            let finder = ScriptedApp(id: AppsKeeper.finder)
            func ask(_ urls: [URL]) throws {
                let list = NSAppleEventDescriptor.list()
                for url in urls { list.insert(NSAppleEventDescriptor(fileURL: url), at: 0) }
                // The password may take a while.
                try finder.send("delo", list, patience: 900)
            }
            if finder.permission(asks: true) == .given {
                do {
                    // Some files go away together with the program that has just quit.
                    try ask(urls.filter(isThere))
                    return
                } catch let refusal as ScriptedApp.Refusal where refusal.code == -128 {
                    // The user has pressed "Cancel".
                    return
                } catch {
                    // One file may have spoiled it for all the others.
                    if let main, isThere(main) { try? ask([main]) }
                }
            }
            for url in urls where isThere(url) {
                let isGone = (try? FileManager.default.trashItem(at: url, resultingItemURL: nil)) != nil
                if !isGone, url == main { return }
            }
        }.value
    }

    static func open() { NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash", isDirectory: true)) }
}
