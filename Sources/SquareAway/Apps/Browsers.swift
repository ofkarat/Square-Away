// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit

/// Opens pages in browsers and closes their tabs. Opening needs nothing. Before closing macOS asks once for every browser
/// whether Square Away may control it; only the addresses of the tabs are looked at, and only then.
enum Browsers {
    struct Browser: Identifiable, Equatable, Sendable {
        let id: String
        let name: String
        let url: URL
    }

    struct Outcome: Equatable, Sendable {
        var done = 0
        /// Browsers that cannot close a tab on request or may not be asked.
        var refused: [String] = []
    }

    private static var web: URL { URL(string: "https://example.com")! }

    /// The programs that open pages of the web; the one macOS uses comes first.
    static func all() -> [Browser] {
        let first = NSWorkspace.shared.urlForApplication(toOpen: web)
        let urls = NSWorkspace.shared.urlsForApplications(toOpen: web).filter { url in
            // The same program may lie on a disk image or in the Trash too.
            url == first || url.path.hasPrefix("/Applications/") || url.path.hasPrefix("/System/") || url.path.hasPrefix(NSHomeDirectory() + "/Applications/")
        }
        var seen: Set<String> = []
        return urls.compactMap { url in
            guard let id = Bundle(url: url)?.bundleIdentifier, seen.insert(id).inserted else { return nil }
            return Browser(id: id, name: AppTraits.shown(url), url: url)
        }
    }

    private static func app(_ page: PageRef) -> URL? {
        page.browser.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) } ?? NSWorkspace.shared.urlForApplication(toOpen: web)
    }

    // MARK: Opening

    /// Opens the pages, each in its browser. A page that is open already comes to the front where the browser may be asked about it.
    @MainActor
    static func open(_ pages: [PageRef]) async -> Outcome {
        var outcome = Outcome()
        for (browser, pages) in Dictionary(grouping: pages.filter { $0.url != nil }, by: app) {
            guard let browser else { continue }
            if DryRun.isOn { outcome.done += pages.count; continue }
            let shown = await Task.detached { Tabs(browser, asks: false)?.show(pages) ?? [] }.value
            let new = pages.filter { !shown.contains($0.id) }.compactMap(\.url), how = NSWorkspace.OpenConfiguration()
            how.activates = false
            if !new.isEmpty, !(await NSWorkspace.shared.opens(new, in: browser, how)) { outcome.refused.append(AppTraits.shown(browser)); continue }
            outcome.done += pages.count
        }
        journal(J("Opened pages: %ld", outcome.done))
        return outcome
    }

    /// What has shown some pages, and the windows its program had before.
    struct Shown: Sendable {
        let browser: String
        /// There may be a new window with nothing but these pages.
        let isApart: Bool
        let before: Set<CGWindowID>
    }

    /// Opens the pages to be shown on a display: in a window of their own where the browser knows how, so that the others stay where they are.
    /// Otherwise in the window in front.
    @MainActor
    static func openApart(_ pages: [PageRef]) async -> (shown: [Shown], outcome: Outcome) {
        var shown: [Shown] = [], outcome = Outcome()
        for (browser, pages) in Dictionary(grouping: pages.filter { $0.url != nil }, by: app) {
            guard let browser, let id = Bundle(url: browser)?.bundleIdentifier else { continue }
            if DryRun.isOn { outcome.done += pages.count; continue }
            let pids = Set(NSRunningApplication.runningApplications(withBundleIdentifier: id).map(\.processIdentifier)), before = Set(ScreenWindow.everywhere().filter { pids.contains($0.pid) }.map(\.id))
            let open = await Task.detached { Tabs(browser, asks: false)?.show(pages, comesForward: true) ?? [] }.value
            if open.count == pages.count {
                outcome.done += pages.count
                shown.append(Shown(browser: id, isApart: false, before: before))
                continue
            }
            let urls = pages.compactMap(\.url), how = NSWorkspace.OpenConfiguration(), isApart = Words(browser)?.isLikeChrome == true
            how.activates = true
            how.addsToRecentItems = false
            let isDone: Bool
            if isApart {
                // A second copy hands the words over to the first one and is gone at once.
                how.createsNewApplicationInstance = !pids.isEmpty
                how.arguments = ["--new-window"] + urls.map(\.absoluteString)
                isDone = await NSWorkspace.shared.opens(in: browser, how)
            } else { isDone = await NSWorkspace.shared.opens(urls, in: browser, how) }
            guard isDone else { outcome.refused.append(AppTraits.shown(browser)); continue }
            outcome.done += pages.count
            shown.append(Shown(browser: id, isApart: isApart, before: before))
        }
        journal(J("Opened pages: %ld", outcome.done))
        return (shown, outcome)
    }

    /// Whether all pages are open. Nil: the browser may not be asked, and this is no reason to ask the user.
    static func areOpen(_ pages: [PageRef]) async -> Bool? {
        let groups = Dictionary(grouping: pages.filter { $0.url != nil }, by: app)
        return await Task.detached { () -> Bool? in
            for (browser, pages) in groups {
                guard let browser, let id = Bundle(url: browser)?.bundleIdentifier, !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty else { return false }
                guard let tabs = Tabs(browser, asks: false) else { return nil }
                if !tabs.has(pages) { return false }
            }
            return true
        }.value
    }

    // MARK: Closing

    /// Closes the tabs that show these pages. A page without a browser of its own is looked for in the one macOS uses.
    static func close(_ pages: [PageRef]) async -> Outcome {
        let groups = Dictionary(grouping: pages.filter { $0.url != nil }, by: app)
        guard !DryRun.isOn else { return Outcome(done: pages.count) }
        let outcome = await Task.detached { () -> Outcome in
            var outcome = Outcome()
            for (browser, pages) in groups {
                guard let browser, let id = Bundle(url: browser)?.bundleIdentifier, !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty else { continue }
                guard let tabs = Tabs(browser, asks: true) else { outcome.refused.append(AppTraits.shown(browser)); continue }
                outcome.done += tabs.close(pages)
            }
            return outcome
        }.value
        journal(J("Closed tabs: %ld", outcome.done))
        return outcome
    }

    /// Whether a browser tells scripts about its tabs at all.
    static func canClose(_ id: String?) -> Bool {
        let url = id.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) } ?? NSWorkspace.shared.urlForApplication(toOpen: web)
        return url.flatMap(Words.init) != nil
    }

    /// The four letters a browser uses for its tabs and their addresses. Safari has its own, the relatives of Chrome share theirs:
    /// all of them say so in their dictionary for scripts.
    struct Words: Equatable, Sendable {
        let tab: String
        let address: String
        /// Chrome and its relatives: they understand the same words at the launch too.
        var isLikeChrome: Bool { tab == "CrTb" }

        init?(_ app: URL) {
            guard let bundle = Bundle(url: app), let name = bundle.infoDictionary?["OSAScriptingDefinition"] as? String,
                  let place = bundle.url(forResource: (name as NSString).pathExtension.isEmpty ? name + ".sdef" : name, withExtension: nil),
                  let text = try? String(contentsOf: place, encoding: .utf8) else { return nil }
            self.init(dictionary: text)
        }

        init?(dictionary: String) {
            func first(_ pattern: String, _ text: String) -> String? {
                guard let place = text.range(of: pattern, options: .regularExpression) else { return nil }
                return String(text[place])
            }
            func code(_ tag: String?) -> String? { tag.flatMap { first("code=\"[^\"]{4}\"", $0) }.map { String($0.dropFirst(6).dropLast()) } }
            guard let kind = first("<class\\s[^>]*name=\"tab\"[\\s\\S]*?</class>", dictionary), let tab = code(first("<class[^>]*>", kind)),
                  let address = code(first("<property\\s[^>]*name=\"URL\"[^>]*>", kind)) else { return nil }
            (self.tab, self.address) = (tab, address)
        }
    }

    /// The tabs of one open browser. Every call waits for the browser: never on the main thread.
    private struct Tabs {
        let browser: ScriptedApp
        let words: Words

        /// Nil: the browser is closed, does not know such questions, or the user does not want them.
        init?(_ app: URL, asks: Bool) {
            guard let words = Words(app), let id = Bundle(url: app)?.bundleIdentifier, !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty else { return nil }
            browser = ScriptedApp(id: id)
            self.words = words
            guard browser.permission(asks: asks) == .given else { return nil }
        }

        private func window(_ number: Int) -> NSAppleEventDescriptor { ScriptedApp.object("cwin", form: "indx", NSAppleEventDescriptor(int32: Int32(number))) }
        private func tab(_ number: Int, _ window: NSAppleEventDescriptor) -> NSAppleEventDescriptor { ScriptedApp.object(words.tab, form: "indx", NSAppleEventDescriptor(int32: Int32(number)), of: window) }

        /// The addresses, window by window.
        private func addresses() -> [[String]] {
            let count = Int((try? browser.count("cwin"))??.int32Value ?? 0)
            guard count > 0 else { return [] }
            return (1...count).map { number in
                let every = ScriptedApp.property(words.address, of: ScriptedApp.every(words.tab, of: window(number)))
                return ((try? browser.get(every)) ?? nil)?.parts.map { $0.stringValue ?? "" } ?? []
            }
        }

        func has(_ pages: [PageRef]) -> Bool {
            let open = addresses().joined()
            return pages.allSatisfy { page in open.contains(where: page.isShown) }
        }

        /// From the last one to the first, so that the numbers of the others stay right.
        func close(_ pages: [PageRef]) -> Int {
            var done = 0
            for (number, tabs) in addresses().enumerated().reversed() {
                for (place, address) in tabs.enumerated().reversed() where pages.contains(where: { $0.isShown(at: address) }) {
                    if (try? browser.send("clos", tab(place + 1, window(number + 1)))) != nil { done += 1 }
                }
            }
            return done
        }

        /// Brings the pages that are open already to the front of their windows. "comesForward": and their windows before the others of the browser.
        func show(_ pages: [PageRef], comesForward: Bool = false) -> Set<UUID> {
            let all = addresses()
            var shown: Set<UUID> = []
            for page in pages {
                for (number, tabs) in all.enumerated() {
                    guard let place = tabs.firstIndex(where: page.isShown) else { continue }
                    let window = window(number + 1)
                    // Chrome counts the tab in front, Safari names it.
                    if (try? browser.set(ScriptedApp.property("acTI", of: window), to: NSAppleEventDescriptor(int32: Int32(place + 1)))) == nil {
                        try? browser.set(ScriptedApp.property("cTab", of: window), to: tab(place + 1, window))
                    }
                    if comesForward { try? browser.set(ScriptedApp.property("pidx", of: window), to: NSAppleEventDescriptor(int32: 1)) }
                    shown.insert(page.id)
                    break
                }
            }
            return shown
        }
    }
}
