// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit

/// The ways out of the app when the red button means quitting.
enum QuitTrial: String, CaseIterable {
    case button, commandW, commandQ

    /// Quits a real window with a real menu while the folders are being looked through. Only an empty temporary folder is looked at, and Finder has nothing to do with it.
    @MainActor func run() -> Never {
        AppPaths.defaults.set(CloseAction.quit.rawValue, forKey: "closing")
        AppPaths.defaults.set(false, forKey: "menuBar")
        AppPaths.defaults.set(false, forKey: "hotKeys")
        let folder = testRoot.appendingPathComponent("Folder")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let app = NSApplication.shared, delegate = AppDelegate()
        app.delegate = delegate
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: nil) { _ in
            MainActor.assumeIsolated {
                AppPaths.defaults.removePersistentDomain(forName: "com.ofkarat.squareaway.tests.app.\(getpid())")
                try? FileManager.default.removeItem(at: testRoot)
                exit(delegate.keeper.folders.isBusy ? 4 : 0)
            }
        }
        // From the run loop, where clicks and keys come from too.
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { _ in
            MainActor.assumeIsolated {
                guard let window = delegate.window, window.isVisible else { exit(2) }
                var nowhere = FolderPlaces()
                (nowhere.home, nowhere.iCloud, nowhere.applications, nowhere.disks) = (false, false, false, false)
                delegate.keeper.folders.tidy(FolderView(), places: nowhere, rules: [FolderRule(path: folder.path, view: FolderView())])
                guard delegate.keeper.folders.isBusy else { exit(3) }
                press(window)
            }
        }
        app.run()
        exit(5)
    }

    @MainActor private func press(_ window: NSWindow) {
        guard self != .button else { return window.standardWindowButton(.closeButton)!.performClick(nil) }
        let letter = self == .commandW ? "w" : "q"
        // The item of the menu with this key. Another program is in front, so the window is named.
        for item in NSApp.mainMenu?.items.compactMap(\.submenu).flatMap(\.items) ?? [] where item.keyEquivalent == letter && item.keyEquivalentModifierMask == .command {
            NSApp.sendAction(item.action!, to: self == .commandW ? window : NSApp, from: item)
            return
        }
        exit(6)
    }
}

@MainActor func quitTests() async {
    await test("the red button, Command-W and Command-Q quit in the middle of tidying, and nothing hangs") {
        for way in QuitTrial.allCases {
            let copy = Process()
            copy.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
            copy.arguments = Array(CommandLine.arguments[1...2]) + [way.rawValue]
            // Nobody asks GitHub, and the window does not come to the front.
            copy.environment = ProcessInfo.processInfo.environment.merging(["SQUAREAWAY_TEST_LOGIN": "1", "SQUAREAWAY_TEST_UPDATES": "http://127.0.0.1:9/latest"]) { $1 }
            try copy.run()
            let isOver = await until(15) { !copy.isRunning }
            if !isOver { copy.terminate(); kill(copy.processIdentifier, SIGKILL) }
            expect(isOver, "\(way.rawValue) hangs")
            if isOver { equal(copy.terminationStatus, 0, way.rawValue) }
        }
    }
}
