// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit

extension NSWorkspace {
    /// Opens a program, or pages and files in it. "program" nil: in the one that belongs to them. False: macOS could not.
    ///
    /// Now and then it has opened everything and still names no program afterwards. The form it offers for Swift stops the whole app then,
    /// so only the error counts here.
    func opens(_ things: [URL] = [], in program: URL? = nil, _ how: OpenConfiguration) async -> Bool {
        await withCheckedContinuation { next in
            let end: @Sendable (NSRunningApplication?, Error?) -> Void = { _, error in next.resume(returning: error == nil) }
            if let program, things.isEmpty {
                openApplication(at: program, configuration: how, completionHandler: end)
            } else if let program {
                open(things, withApplicationAt: program, configuration: how, completionHandler: end)
            } else if let thing = things.first {
                open(thing, configuration: how, completionHandler: end)
            } else {
                next.resume(returning: false)
            }
        }
    }
}
