// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit

/// Finder keeps the views in memory and writes them down when it quits, so it has to be away while they change.
@MainActor
enum FinderControl {
    private static let id = "com.apple.finder"
    private static var running: NSRunningApplication? { NSRunningApplication.runningApplications(withBundleIdentifier: id).first { !$0.isTerminated } }

    /// False when Finder would not go: nothing may be written then.
    static func quit() async -> Bool {
        guard let finder = running else { return true }
        finder.terminate()
        if await wait(8, until: { running == nil }) { return true }
        journal(J("Finder did not quit by itself in 8 seconds"))
        running?.forceTerminate()
        return await wait(4, until: { running == nil })
    }

    /// Opens Finder anew. A copy that has come back meanwhile still remembers the old views, so it goes first.
    static func open() async {
        running?.forceTerminate()
        _ = await wait(3) { running == nil }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return }
        let how = NSWorkspace.OpenConfiguration()
        how.activates = false
        _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: how)
    }

    private static func wait(_ seconds: Double, until isDone: () -> Bool) async -> Bool {
        for _ in 0..<Int(seconds * 10) {
            if isDone() { return true }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        return isDone()
    }

    // MARK: The view of folders that have none of their own yet, new ones above all

    /// Folders get this view already: Finder may stay open.
    static func isStandard(_ view: FolderView) -> Bool { changes(for: view).isEmpty }

    static func setStandard(_ view: FolderView) {
        for (key, value) in changes(for: view) { CFPreferencesSetAppValue(key as CFString, value as CFPropertyList, id as CFString) }
        CFPreferencesAppSynchronize(id as CFString)
    }

    /// The settings of Finder that say something else, with their new values.
    private static func changes(for view: FolderView) -> [String: Any] {
        var changes: [String: Any] = [:]
        func value(_ key: String) -> Any? { CFPreferencesCopyAppValue(key as CFString, id as CFString) }
        func want(_ key: String, _ wanted: String) { if value(key) as? String != wanted { changes[key] = wanted } }
        want("FXPreferredGroupBy", view.group.rawValue)
        want("FXArrangeGroupViewBy", view.sort.preference)
        if value("FK_ArrangeBy") != nil { want("FK_ArrangeBy", view.group.rawValue) }
        for name in ["StandardViewSettings", "FK_StandardViewSettings", "ICloudViewSettings", "TrashViewSettings", "ComputerViewSettings", "NetworkViewSettings"] {
            guard let old = value(name) as? [String: Any] else { continue }
            var new = old
            new["GroupBy"] = view.group.rawValue
            for (part, key) in [("IconViewSettings", "arrangeBy"), ("GalleryViewSettings", "arrangeBy"), ("ListViewSettings", "sortColumn"), ("ExtendedListViewSettingsV2", "sortColumn")] {
                guard var values = new[part] as? [String: Any] else { continue }
                values[key] = view.sort.rawValue
                new[part] = values
            }
            if !(new as NSDictionary).isEqual(to: old) { changes[name] = new }
        }
        return changes
    }
}
