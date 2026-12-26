// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit

/// Goes from one program to the next: opens it, gives its window the place and the size, and quits it again. Every program remembers
/// where its window stood. With all of them open at once the Dock gets lower than it usually is, and so would the windows.
@MainActor
final class Tour: ObservableObject {
    struct Stop: Equatable {
        let number: Int, count: Int
        let app: AppRef
    }

    struct Report: Equatable {
        var done = 0
        /// Programs without a window, or with one that stays where it is.
        var missed: [String] = []
    }

    /// Where it is now. Nil: it is at home.
    @Published private(set) var stop: Stop?
    /// It ends after this program.
    @Published private(set) var isEnding = false
    /// What has come of it, when it is over.
    @Published private(set) var report: Report?

    private let apps: AppsKeeper
    private let windows: WindowKeeper

    init(_ apps: AppsKeeper, _ windows: WindowKeeper) { (self.apps, self.windows) = (apps, windows) }

    /// Programs of macOS that do more than show a window as soon as they open: they cover the display, take a picture of it, turn on the camera or
    /// get ready to move the whole Mac. Nobody visits them unless the user says so.
    static let strange: Set<String> = ["com.apple.launchpad.launcher", "com.apple.apps.launcher", "com.apple.exposelauncher", "com.apple.backup.launcher", "com.apple.siri.launcher", "com.apple.Siri", "com.apple.screenshot.launcher",
                                       "com.apple.MigrateAssistant", "com.apple.bootcampassistant", "com.apple.PhotoBooth", "com.apple.FaceTime", "com.apple.Magnifier"]

    /// "options": asked before every program, the user may still change something. The programs that were open before stay open.
    func go(_ list: [AppRef], _ options: () -> WindowKeeper.Options) async {
        guard stop == nil, !list.isEmpty else { return }
        // It takes minutes, and nobody touches the keys meanwhile.
        let awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Going from program to program")
        var report = Report()
        for (index, app) in list.enumerated() where !isEnding {
            stop = Stop(number: index + 1, count: list.count, app: app)
            var now = options()
            now.turn = index
            if await visit(app, now) { report.done += 1 } else { report.missed.append(app.name) }
        }
        (stop, isEnding) = (nil, false)
        ProcessInfo.processInfo.endActivity(awake)
        journal(J("One after another: %1$ld of %2$ld", report.done, list.count))
        self.report = report
    }

    func end() { isEnding = stop != nil }

    /// True: the window of the program is in its place.
    private func visit(_ app: AppRef, _ options: WindowKeeper.Options) async -> Bool {
        guard !DryRun.isOn else {
            try? await Task.sleep(nanoseconds: 100_000_000)
            return true
        }
        let wasOpen = apps.open.contains(app.id)
        guard await apps.bringForward(app.id) else { return false }
        var isDone = false, known: Set<CGWindowID> = []
        // The first window may only say hello, and the right one comes after it.
        for _ in 0..<3 where !isDone {
            guard let window = await windows.settled(app.id, besides: known, within: known.isEmpty ? wasOpen ? 4 : 10 : 5) else { break }
            isDone = await windows.arrange(options, only: [app.id]).map { $0.done > 0 } ?? false
            known.insert(window.id)
        }
        guard !wasOpen else { return isDone }
        // It writes down where the window is.
        try? await Task.sleep(nanoseconds: 400_000_000)
        _ = await apps.close([app], isQuiet: true)
        return isDone
    }
}
