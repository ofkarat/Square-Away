// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit

@MainActor func planTests() async {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Kyiv")!
    func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))! }

    // December 25, 2026 is a Friday.
    await test("the first time: today if it is still ahead, otherwise the next suitable day") {
        equal(PlannedTask.first(hour: 23, minute: 0, .never, now: date(25, 22), calendar: calendar), date(25, 23))
        equal(PlannedTask.first(hour: 9, minute: 30, .never, now: date(25, 22), calendar: calendar), date(26, 9, 30))
        equal(PlannedTask.first(hour: 9, minute: 0, .workdays, now: date(25, 22), calendar: calendar), date(28, 9))
        equal(PlannedTask.first(hour: 9, minute: 0, .weekend, now: date(28, 8), calendar: calendar), calendar.date(from: DateComponents(year: 2027, month: 1, day: 2, hour: 9)))
    }
    await test("a task is done once at its time, a late one is only moved on") {
        let defaults = UserDefaults(suiteName: "com.ofkarat.squareaway.tests.plan")!
        defaults.removePersistentDomain(forName: "com.ofkarat.squareaway.tests.plan")
        var now = Date(), done: [UUID] = []
        let planner = Planner(defaults: defaults) { now }
        planner.perform = { done.append($0.id) }
        let app = AppRef(id: "com.example.app", name: "Example")
        let once = PlannedTask(action: .open, apps: [app], date: now.addingTimeInterval(600))
        var daily = PlannedTask(action: .close, apps: [app], date: now.addingTimeInterval(700))
        daily.repetition = .daily
        planner.add(daily); planner.add(once)
        equal(planner.tasks.map(\.id), [once.id, daily.id], "in the order of time")
        planner.look(); equal(done, []); expect(planner.upcoming == nil)
        now += 601; planner.look(); equal(done, [once.id]); equal(planner.tasks.map(\.id), [daily.id])
        now += 50; planner.look(); equal(planner.upcoming?.id, daily.id, "a minute before closing there is a question")
        planner.postpone(planner.upcoming!); equal(planner.tasks.count, 2, "once more in a quarter of an hour, and every day as before")
        now += 24 * 3600 * 2; planner.look(); equal(done, [once.id], "too late to catch up"); equal(planner.tasks.count, 1)
        expect(planner.tasks[0].date > now)
        equal(Planner(defaults: defaults) { now }.tasks, planner.tasks, "kept for the next launch")
        planner.set(daily.id, isOn: false); now += 24 * 3600; planner.look(); equal(done, [once.id], "switched off")
        planner.remove(daily.id); equal(planner.tasks, [])
        defaults.removePersistentDomain(forName: "com.ofkarat.squareaway.tests.plan")
    }
    await test("a rule waits for its event and never goes by the clock") {
        let defaults = UserDefaults(suiteName: "com.ofkarat.squareaway.tests.plan")!
        defaults.removePersistentDomain(forName: "com.ofkarat.squareaway.tests.plan")
        var now = Date(), done: [UUID] = []
        let planner = Planner(defaults: defaults) { now }
        planner.perform = { done.append($0.id) }
        let chat = AppRef(id: "com.example.chat", name: "Chat")
        let first = PlannedTask(action: .open, apps: [chat], date: now, event: RuleEvent(kind: .opened, app: chat)), second = PlannedTask(action: .closeOthers, apps: [], date: now.addingTimeInterval(-90), event: RuleEvent(kind: .displayRemoved))
        planner.add(first); planner.add(second); planner.add(PlannedTask(action: .open, apps: [chat], date: now.addingTimeInterval(60)))
        equal(planner.tasks.last?.id, second.id, "what goes by the clock comes first")
        planner.look(); equal(done, []); expect(planner.upcoming == nil)
        planner.happened(.opened, "com.example.other"); planner.happened(.quit, chat.id); planner.happened(.woke); equal(done, [])
        planner.happened(.opened, chat.id); equal(done, [first.id]); planner.happened(.opened, chat.id); equal(done, [first.id], "rules do not chase each other")
        now += 6; planner.happened(.opened, chat.id); planner.happened(.displayRemoved); equal(done, [first.id, first.id, second.id])
        planner.set(second.id, isOn: false); now += 6; planner.happened(.displayRemoved); equal(done.count, 3)
        equal(Planner(defaults: defaults) { now }.tasks, planner.tasks, "kept for the next launch")
        let old = try JSONDecoder().decode([PlannedTask].self, from: Data(#"[{"id":"6B1B36C5-7B0A-4C07-9E1B-5A1D0F7C2C11","action":"minimize","apps":[],"date":0,"repetition":"daily","isOn":true}]"#.utf8))
        equal(old.first?.action, .hide); expect(old.first?.event == nil && old.first?.display == nil, "a task of version 2.0")
        var film = PlannedTask(action: .open, apps: [], pages: [PageRef(address: "example.com")], display: .connected, date: now, event: RuleEvent(kind: .displayAdded))
        planner.add(film); equal(Planner(defaults: defaults) { now }.tasks.last, film); film.display = .named(id: "1-2-3", name: "TV"); planner.replace(film); equal(Planner(defaults: defaults) { now }.tasks.last?.display, film.display)
        defaults.removePersistentDomain(forName: "com.ofkarat.squareaway.tests.plan")
    }
}

@MainActor func setTests() async {
    await test("addresses the way people write them") {
        equal(PageRef.url("youtube.com")?.absoluteString, "https://youtube.com"); equal(PageRef.url(" http://localhost:3000/a ")?.absoluteString, "http://localhost:3000/a")
        for wrong in ["", "youtube", "two words.com", "file:///etc/hosts", "javascript:alert(1)", ".com", "com."] { expect(PageRef.url(wrong) == nil, wrong) }
        equal(PageRef(address: "https://www.YouTube.com/").title, "youtube.com"); equal(PageRef(address: "docs.google.com/document/u/0").title, "docs.google.com/document/u/0")
    }
    await test("which tab is the page") {
        let site = PageRef(address: "youtube.com"), feed = PageRef(address: "https://youtube.com/feed/"), video = PageRef(address: "youtube.com/watch?v=abc")
        expect(site.isShown(at: "https://www.youtube.com/watch?v=1")); expect(!site.isShown(at: "https://music.youtube.com/")); expect(!site.isShown(at: "https://notyoutube.com/")); expect(!site.isShown(at: "about:blank"))
        expect(feed.isShown(at: "https://www.youtube.com/feed/library")); expect(!feed.isShown(at: "https://www.youtube.com/feedback")); expect(!feed.isShown(at: "https://www.youtube.com/"))
        expect(video.isShown(at: "https://www.youtube.com/watch?t=5&v=abc")); expect(!video.isShown(at: "https://www.youtube.com/watch?v=abcd"))
        expect(!PageRef(address: "localhost:3000").isShown(at: "http://localhost:4000/"))
    }
    await test("the words of Safari and of Chrome for their tabs") {
        let safari = #"<suite><class name="tab" plural="tabs" code="bTab" description="A tab."><cocoa class="T"/><property name="source" code="conT" type="text"/><property name="URL" code="pURL" type="text"/></class></suite>"#
        let chrome = "<class name=\"window\" code=\"cwin\">\n<property name=\"URL\" code=\"none\"/></class>\n<class name=\"tab\" code=\"CrTb\">\n  <property name=\"id\" code=\"ID  \"/>\n  <property name=\"URL\" code=\"URL \" type=\"text\">\n</property></class>"
        let a = Browsers.Words(dictionary: safari), b = Browsers.Words(dictionary: chrome)
        equal(a?.tab, "bTab"); equal(a?.address, "pURL"); equal(b?.tab, "CrTb"); equal(b?.address, "URL ")
        expect(Browsers.Words(dictionary: "<class name=\"document\" code=\"docu\"/>") == nil)
    }
    await test("a file of a set is found again after it was moved or renamed, but not in the Trash") {
        let files = FileManager.default, folder = testRoot.appendingPathComponent("Files")
        try files.createDirectory(at: folder.appendingPathComponent(".Trash"), withIntermediateDirectories: true)
        let first = folder.appendingPathComponent("Chapter one.txt"), second = folder.appendingPathComponent("Chapter two.txt")
        try Data("one".utf8).write(to: first)
        let file = try JSONDecoder().decode(FileRef.self, from: JSONEncoder().encode(FileRef(first)))
        equal(file.url?.path, first.path); expect(file.app != nil); expect(!Files.isScript(file))
        // Most programs save by putting a new file in the place of the old one.
        try Data("two".utf8).write(to: first, options: .atomic); equal(file.url?.path, first.path)
        let kept = FileRef(first)
        try files.moveItem(at: first, to: second); equal(kept.url?.lastPathComponent, second.lastPathComponent); equal(kept.name, files.displayName(atPath: second.path))
        try files.moveItem(at: second, to: folder.appendingPathComponent(".Trash/Chapter two.txt")); expect(kept.url == nil && kept.app == nil); equal(kept.name, files.displayName(atPath: first.path))
        let result = await Files.open([kept], inFront: true); equal(result, .init(missing: [kept.name]))
        for (name, isScript) in [("start.command", true), ("Build.TOOL", true), ("start.sh", false), ("notes.md", false)] {
            let place = folder.appendingPathComponent(name)
            try Data("#!/bin/sh\n".utf8).write(to: place)
            equal(Files.isScript(FileRef(place)), isScript, name)
        }
    }
    await test("a script that is at work already is known by what its shell was started with") {
        let script = testRoot.appendingPathComponent("wait a little.command"), shell = Process()
        try Data("#!/bin/sh\nread line\n".utf8).write(to: script)
        expect(!Files.arguments().contains(script.path))
        shell.executableURL = URL(fileURLWithPath: "/bin/sh"); shell.arguments = [script.path]; shell.standardInput = Pipe()
        try shell.run()
        expect(await until { Files.arguments().contains(script.path) })
        shell.terminate(); shell.waitUntilExit()
        expect(!Files.arguments().contains(script.path))
        /// "gap": the zeros after the path of the program.
        func text(_ count: UInt8, _ words: [String], _ gap: Int) -> ArraySlice<UInt8> {
            var text: [UInt8] = [count, 0, 0, 0]
            text += Array(words[0].utf8)
            text += [UInt8](repeating: 0, count: gap)
            for word in words.dropFirst() { text += Array(word.utf8) + [0] }
            return text[...]
        }
        equal(Files.arguments(in: text(2, ["/bin/sh", "sh", "/a b.command", "HOME=/x"], 5)), ["sh", "/a b.command"]); equal(Files.arguments(in: text(3, ["/x", "x", "", "y"], 1)), ["x", "", "y"])
        equal(Files.arguments(in: []), []); equal(Files.arguments(in: [9, 0, 0, 0]), []); equal(Files.arguments(in: text(255, ["/x", "x"], 1)), ["x", ""])
    }
    await test("a set with a file: the first click opens it even when its program is open already, the next one closes what was opened") {
        let name = "com.ofkarat.squareaway.tests.sets", defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = Settings(defaults: defaults), keeper = Housekeeper(settings: settings, defaults: defaults), text = testRoot.appendingPathComponent("Letter.txt")
        try Data("Dear".utf8).write(to: text)
        let file = FileRef(text)
        @MainActor func press(_ set: AppSet) async -> String? {
            keeper.notices.hide()
            keeper.press(set)
            _ = await until { keeper.notices.notice != nil }
            return keeper.notices.notice?.text
        }
        let alone = AppSet(name: "Letter", apps: [], files: [file])
        expect(keeper.canOpen(alone) && !keeper.canClose(alone)); equal(await press(alone), L("Opened files: %ld", 1)); equal(await press(alone), L("Opened files: %ld", 1), "there is nothing to close")
        // Nothing is really closed here. Without any open program there is nothing to try it with.
        guard let app = keeper.apps.targets(.closeOthers, []).first else { return }
        let set = AppSet(name: "Work", apps: [app], files: [file]), plain = AppSet(name: "Plain", apps: [app])
        expect(keeper.isWhole(set) && keeper.canOpen(set) && keeper.canClose(set)); expect(!keeper.canOpen(plain))
        equal(await press(set), L("Opened files: %ld", 1)); equal(await press(set), L("Closed apps: %ld. The Mac sighed with relief", 1)); equal(await press(set), L("Opened files: %ld", 1), "and once more from the beginning")
        equal(await press(plain), L("Closed apps: %ld. The Mac sighed with relief", 1), "without a file as before")
        expect(!keeper.others(than: set).contains { $0.id == app.id || $0.id == file.app?.id })
    }
    await test("the signs of the sets are there in this macOS") {
        equal(Set(SetLook.symbols).count, SetLook.symbols.count); equal(SetLook.symbols.count % 12, 0); expect(SetLook.symbols.contains(SetLook().symbol))
        for symbol in SetLook.symbols + Page.allCases.map(\.symbol) + PanelBlock.allCases.map(\.symbol) + AppAction.allCases.map(\.symbol) { expect(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil, symbol) }
    }
}
