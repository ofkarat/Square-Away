// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit
import Carbon.HIToolbox

@MainActor func settingsTests() async {
    let name = "com.ofkarat.squareaway.tests.settings", defaults = UserDefaults(suiteName: name)!

    await test("the first launch: everything useful is on, nothing surprising happens") {
        defaults.removePersistentDomain(forName: name)
        let settings = Settings(defaults: defaults)
        equal(settings.theme, .blueprint); equal(settings.icon, .blueprint); equal(settings.language, .system); expect(!settings.followsSystem)
        expect(settings.showsInMenuBar); expect(settings.usesHotKeys); expect(settings.isWindowOpen); expect(!settings.hasSaidWhereItIs)
        equal(settings.closing, .dock); equal(CloseAction.allCases, [.dock, .menuBar, .quit]); equal(Page.settings, .general); equal(Page.allCases, [.apps, .swap, .windows, .displays, .folders, .removal, .general, .menu, .support, .about]); expect(settings.playsSounds); expect(settings.tellsWhenDone); equal(settings.sounds, [.tidied: .blocks, .removed: .broom])
        equal(settings.keyStart.text, "⌃⌥⌘"); equal(["hide", "bringBack", "arrange", "move", "swap"].map { settings.combo($0)?.text }, ["⌃⌥⌘H", "⌃⌥⌘B", "⌃⌥⌘A", "⌃⌥⌘M", "⌃⌥⌘S"]); equal(settings.keys.count, 5)
        equal(settings.layout, .center); equal(settings.gap, nil, "as in macOS"); equal(settings.leftOut, nil); expect(settings.windowOptions.isLikeSystem); equal(settings.windowOptions.gap, SystemTiles.gap); expect(settings.restoresLayouts); expect(!settings.takesMinimized); expect(settings.takesFullScreen); expect(settings.homes.isEmpty && settings.film == nil); equal(settings.arrival, .fill)
        equal(settings.folderView, FolderView(group: .kind, sort: .name)); expect(settings.places.projects && !settings.places.library); expect(!settings.places.isEmpty)
        expect(settings.sets.isEmpty && settings.layouts.isEmpty && settings.appPlaces.isEmpty && settings.rules.isEmpty && settings.pairs.isEmpty); equal(settings.swap, QuickSwitch()); expect(settings.swap.mutes && !settings.swap.closes)
    }
    await test("what is chosen is there again after the next launch") {
        defaults.removePersistentDomain(forName: name)
        let settings = Settings(defaults: defaults), app = AppRef(id: "com.example.app", name: "Example")
        settings.theme = .ship; settings.icon = .ship; settings.gap = 16; settings.leftOut = ["b", "a"]; settings.showsInMenuBar = false; settings.places.library = true; settings.appPlaces = [AppPlace(app: app, layout: .left), AppPlace(app: AppRef(id: "com.example.film", name: "Film"), layout: nil)]
        settings.sets = [AppSet(name: "Work", apps: [app], pages: [PageRef(address: "example.com")], files: [FileRef(repository.appendingPathComponent("README.md"))], look: SetLook(symbol: "book", tint: .green, hasFrame: true))]; settings.isWindowOpen = false
        settings.closing = .quit; settings.swap = QuickSwitch(away: .chosen, apps: [app], closes: true, mutes: false); settings.keys["arrange"] = nil; settings.keys[settings.sets[0].id.uuidString] = 18
        settings.keyStart = KeyStart(marks: UInt32(controlKey | shiftKey)); settings.pairs = [AppPair(first: app, second: nil)]; settings.sounds = [.tidied: .bell, .rule: .blocks]
        settings.panel.move(from: 0, to: 3); settings.panel.setStyle = .icon
        settings.homes = [AppHome(app: app, display: .connected), AppHome(app: AppRef(id: "com.example.film", name: "Film"), display: .named(id: "1-2-3", name: "TV"))]; settings.arrival = .same; settings.film = .named(id: "1-2-3", name: "TV")
        let again = Settings(defaults: defaults)
        equal(again.theme, .ship); equal(again.icon, .ship); equal(again.gap, 16); equal(again.leftOut, ["a", "b"]); expect(!again.windowOptions.isLikeSystem && again.windowOptions.gap == 16); expect(!again.showsInMenuBar); expect(again.places.library); equal(again.appPlaces, settings.appPlaces); equal(again.sets, settings.sets); expect(!again.isWindowOpen)
        equal(again.closing, .quit); equal(again.swap, settings.swap); expect(again.keys["arrange"] == nil); equal(again.combo(again.sets[0].id.uuidString)?.text, "⌃⇧1"); equal(again.pairs, settings.pairs); equal(again.sounds, settings.sounds, "silence too"); equal(again.panel, settings.panel)
        equal(again.untouched, ["com.example.film"]); equal(again.windowOptions.own, ["com.example.app": .left])
        equal(again.homes, settings.homes); equal(again.arrival, .same); equal(again.film, settings.film); equal(again.windowOptions.homes, ["com.example.app": .connected, "com.example.film": .named(id: "1-2-3", name: "TV")])
        again.film = nil; expect(Settings(defaults: defaults).film == nil)
        defaults.set("neon", forKey: "theme"); defaults.set(13, forKey: "gap"); defaults.set(optionKey | shiftKey, forKey: "keyStart"); defaults.set(["tidied": "gong"], forKey: "soundChoices")
        equal(Settings(defaults: defaults).theme, .blueprint, "unknown words are of no harm"); equal(Settings(defaults: defaults).gap, nil); again.gap = 0; equal(Settings(defaults: defaults).gap, 0); again.gap = nil; equal(Settings(defaults: defaults).gap, nil)
        equal(Settings(defaults: defaults).keyStart, .standard, "these two are for typing"); expect(Settings(defaults: defaults).sounds[.tidied] == nil)
        defaults.removePersistentDomain(forName: name)
    }
    await test("what version 2.0 has saved is understood") {
        defaults.removePersistentDomain(forName: name)
        defaults.set(Data(#"[{"id":"com.example.film","name":"Film"}]"#.utf8), forKey: "excluded")
        defaults.set(Data(#"[{"id":"6B1B36C5-7B0A-4C07-9E1B-5A1D0F7C2C11","name":"Work","apps":[{"id":"com.example.app","name":"Example"}]}]"#.utf8), forKey: "sets")
        let settings = Settings(defaults: defaults)
        equal(settings.untouched, ["com.example.film"]); equal(settings.sets.first?.name, "Work"); equal(settings.sets.first?.look, SetLook()); equal(settings.sets.first?.deed, .toggle); equal(settings.sets.first?.pages, []); equal(settings.sets.first?.files, [])
        expect(defaults.object(forKey: "excluded") == nil, "the old words are gone"); equal(Settings(defaults: defaults).untouched, ["com.example.film"])
        defaults.removePersistentDomain(forName: name)
    }
    await test("what version 3.0 has saved: every shortcut keeps its key, a single key too, and the first of two equal ones stays") {
        defaults.removePersistentDomain(forName: name)
        let work = "6B1B36C5-7B0A-4C07-9E1B-5A1D0F7C2C11", film = "0F0E7C36-3D0B-4F51-8C55-2E1D8B0F6A22", play = "A3C5B8E1-52C4-4E0B-9B43-7C0C7F5D1B33"
        defaults.set(Data(#"[{"id":"\#(work)","name":"Work","apps":[]},{"id":"\#(film)","name":"Film","apps":[]},{"id":"\#(play)","name":"Play","apps":[]}]"#.utf8), forKey: "sets")
        // Command-Shift-H; Return alone; the arranging has none; Control-1; H once more; the same Return as the quick way back.
        defaults.set(Data(#"{"hide":{"key":4,"modifiers":768},"bringBack":{"key":36,"modifiers":0},"swap":{"key":122,"modifiers":0},"\#(work)":{"key":18,"modifiers":4096},"\#(film)":{"key":4,"modifiers":6400},"\#(play)":{"key":36,"modifiers":256}}"#.utf8), forKey: "keys")
        defaults.set(false, forKey: "sounds")
        defaults.set(Data(#"{"home":true,"iCloud":true,"applications":false,"disks":true,"library":true,"sparesProjects":true}"#.utf8), forKey: "tidiedPlaces")
        for _ in 0..<2 {
            let settings = Settings(defaults: defaults)
            equal(settings.keyStart, .standard); equal(settings.keys, ["hide": 4, "bringBack": 36, "swap": 122, work: 18, "move": 46], "the command of version 3.4 gets its key")
            equal(settings.combo("hide")?.text, "⌃⌥⌘H"); equal(settings.combo("bringBack")?.text, "⌃⌥⌘↩"); equal(settings.combo("swap")?.text, "⌃⌥⌘F1")
            expect(!settings.playsSounds, "switched off is switched off"); equal(settings.sounds[.tidied], .blocks); equal(settings.sets.map(\.name), ["Work", "Film", "Play"])
            expect(settings.places.projects, "the old choice does not count"); expect(settings.places.library && !settings.places.applications)
            expect(defaults.object(forKey: "keys") == nil)
        }
        defaults.removePersistentDomain(forName: name)
    }
    await test("what version 3.3 has saved: the command for the displays gets its key once, and only if nobody has it") {
        let code = try JSONEncoder().encode(["hide": UInt32(4)]), taken = try JSONEncoder().encode(["hide": UInt32(46)])
        for (saved, keys) in [(code, ["hide": UInt32(4), "move": 46]), (taken, ["hide": 46])] {
            defaults.removePersistentDomain(forName: name)
            defaults.set(saved, forKey: "keyCodes")
            let settings = Settings(defaults: defaults)
            equal(settings.keys, keys); settings.keys["move"] = nil; settings.keys["hide"] = 4
            equal(Settings(defaults: defaults).keys, ["hide": 4], "taken away is taken away")
        }
        defaults.removePersistentDomain(forName: name)
    }
    await test("the red button without the icon in the menu bar: the note says that the app stays in the Dock") {
        defer { Loc.apply(.system) }
        for (language, text) in [(AppLanguage.en, "The icon in the menu bar is off, so I stay in the Dock."), (.ru, "Значок в строке меню выключен, поэтому я остаюсь в Dock."), (.uk, "Значок у рядку меню вимкнено, тому я залишаюся в Dock.")] {
            Loc.apply(language)
            equal(CloseAction.menuBar.note(hasIcon: false), text)
        }
        for language in AppLanguage.all {
            Loc.apply(language)
            for action in CloseAction.allCases { equal(action.note(hasIcon: false) == action.note(hasIcon: true), action != .menuBar, "\(language.rawValue), \(action)") }
        }
    }
    await test("the icon in the Dock comes and goes with the window, or stays") {
        @MainActor func isNeeded(_ hasWindow: Bool, _ inMenuBar: Bool, _ closing: CloseAction) -> Bool { DockIcon.isNeeded(hasWindow: hasWindow, showsInMenuBar: inMenuBar, closing: closing) }
        expect(isNeeded(true, true, .menuBar)); expect(isNeeded(true, false, .menuBar))
        expect(!isNeeded(false, true, .menuBar)); expect(isNeeded(false, true, .dock)); expect(isNeeded(false, false, .menuBar), "the only way back")
    }
    await test("the panel: blocks change places, the last one stays") {
        var panel = PanelLayout()
        equal(panel.scheme, .usual); panel.choose(.quick); equal(panel.shown, [.hiding, .sets]); equal(panel.scheme, .quick)
        panel.move(from: PanelBlock.allCases.firstIndex(of: .sets)!, to: 0); equal(panel.shown, [.sets, .hiding]); equal(panel.scheme, nil); panel.move(from: 0, to: 99); equal(panel.shown, [.sets, .hiding])
        panel.set(.hiding, false); panel.set(.sets, false); equal(panel.shown, [.sets]); expect(!panel.canTurnOff(.sets))
        for tile in WindowLayout.allCases { panel.set(tile, true) }
        equal(panel.tiles.count, PanelLayout.mostTiles)
        for tile in WindowLayout.allCases { panel.set(tile, false) }
        equal(panel.tiles.count, 1)
        equal(try JSONDecoder().decode(PanelLayout.self, from: JSONEncoder().encode(panel)), panel)
        let other = try JSONDecoder().decode(PanelLayout.self, from: Data(#"{"order":["sets","teleport","sets","hiding"],"on":["teleport"],"tiles":["spiral"],"setStyle":"huge"}"#.utf8))
        equal(Array(other.order.prefix(2)), [.sets, .hiding]); equal(other.order.count, PanelBlock.allCases.count); equal(other.on, PanelLayout().on); equal(other.tiles, PanelLayout().tiles); equal(other.setStyle, .full)
        // Up to version 3.1 the open programs stood above the sets and pushed them away.
        let old = try JSONDecoder().decode(PanelLayout.self, from: Data(#"{"order":["hiding","swap","open","sets","windows","layouts","folders","closing","next"],"on":["sets","open"]}"#.utf8))
        equal(old.order, PanelBlock.allCases); equal(old.shown, [.sets, .open])
        // Up to version 3.3 there was no block for the displays: it comes right after the windows, and it is to be seen where they are.
        for (on, shown) in [(#"["hiding","sets","windows","closing","next"]"#, PanelLayout.Scheme.usual.blocks), (#"["hiding","sets"]"#, PanelLayout.Scheme.quick.blocks)] {
            let old = try JSONDecoder().decode(PanelLayout.self, from: Data(#"{"order":["hiding","swap","sets","open","windows","layouts","folders","closing","next"],"on":\#(on)}"#.utf8))
            equal(old.order, PanelBlock.allCases); equal(old.shown, shown); expect(old.scheme != nil)
        }
    }
    await test("a dragged row goes past its neighbours") {
        let rows: [CGFloat] = [50, 50, 80, 50]
        func place(_ start: Int, _ distance: CGFloat) -> [CGFloat] { let p = Reorder.place(heights: rows, start: start, distance: distance); return [CGFloat(p.index), p.offset] }
        equal(place(0, 0), [0, 0]); equal(place(0, 20), [0, 20])
        equal(place(0, 30), [1, -20], "past the middle of the next one"); equal(place(0, 1000)[0], 3); equal(place(3, -1000)[0], 0)
        equal(place(9, 5), [9, 0], "a row that is not there")
    }
    /// Everything that can be chosen, one line for each published property.
    @MainActor func choices(_ s: Settings) -> [Choice] {
        ([s.theme, s.followsSystem, s.dayTheme, s.nightTheme, s.language, s.icon, s.showsInMenuBar, s.panel, s.closing, s.playsSounds, s.sounds, s.tellsWhenDone, s.usesHotKeys, s.keyStart, s.keys, s.sets, s.swap, s.pairs,
          s.layout, s.windowSize, s.gap, s.leftOut, s.takesMinimized, s.takesFullScreen, s.appPlaces, s.layouts, s.restoresLayouts, s.homes, s.arrival, s.film, s.folderView, s.places, s.rules] as [any Equatable]).map(Choice.init)
    }
    let app = AppRef(id: "com.example.app", name: "Example")
    /// One change of each kind that is more than a matter of taste.
    let changes: [@MainActor (Settings) -> Void] = [
        { $0.language = .de }, { $0.showsInMenuBar = false }, { $0.panel.choose(.quick) }, { $0.closing = .quit }, { $0.playsSounds = false }, { $0.sounds[.rule] = .bell }, { $0.tellsWhenDone = false },
        { $0.usesHotKeys = false }, { $0.keyStart = KeyStart(marks: UInt32(controlKey | shiftKey)) }, { $0.keys["swap"] = nil }, { $0.sets = [AppSet(name: "Work", apps: [app])] }, { $0.swap.closes = true }, { $0.pairs = [AppPair()] },
        { $0.windowSize.width = 0.5 }, { $0.gap = 0 }, { $0.leftOut = [] }, { $0.takesMinimized = true }, { $0.takesFullScreen = false }, { $0.appPlaces = [AppPlace(app: app, layout: .left)] },
        { $0.layouts = [SavedLayout(name: "Layout 1", date: Date(), displays: [], windows: [])] }, { $0.restoresLayouts = false }, { $0.homes = [AppHome(app: app, display: .connected)] }, { $0.arrival = .center }, { $0.film = .connected }, { $0.folderView.sort = .size }, { $0.places.library = true }, { $0.rules = [FolderRule(path: "/tmp", view: FolderView())] }]
    let taste: [@MainActor (Settings) -> Void] = [{ $0.theme = .ship }, { $0.followsSystem = true }, { $0.dayTheme = .zen }, { $0.nightTheme = .ship }, { $0.icon = .ship }, { $0.panel.theme = "light" }, { $0.layout = .grid }]

    await test("reset: every choice is as on the first day, and what has happened is not a choice") {
        defaults.removePersistentDomain(forName: name)
        let s = Settings(defaults: defaults), keeper = Housekeeper(settings: s, defaults: defaults), usual = choices(s), updates = UpdateController(defaults: defaults, installer: nil)
        // The look of macOS is no choice; everything else is in the list.
        equal(Mirror(reflecting: s).children.filter { $0.label?.hasPrefix("_") == true }.count, usual.count + 1)
        for change in changes + taste { change(s) }
        s.hasSaidWhereItIs = true; s.isWindowOpen = false; updates.isAutomatic = false
        keeper.planner.add(PlannedTask(action: .close, apps: [app], date: Date().addingTimeInterval(9000)))
        defaults.set("{{1, 2}, {3, 4}}", forKey: "window")
        for (one, other) in zip(choices(s), usual) { expect(one != other, "not changed by the test: \(one)") }

        FactoryReset.run(s, updates, keeper, defaults: defaults)
        equal(choices(s), usual); expect(updates.isAutomatic && !s.hasSaidWhereItIs && !s.isWindowOpen); equal(Loc.code, Loc.resolve(.system), "the language too")
        expect(keeper.planner.tasks.isEmpty && keeper.planner.upcoming == nil)
        for key in Settings.names + ["window"] { expect(defaults.object(forKey: key) == nil, "\(key) is still saved") }
        equal(choices(Settings(defaults: defaults)), usual, "after the next launch as well"); expect(Housekeeper(settings: s, defaults: defaults).planner.tasks.isEmpty)
        defaults.removePersistentDomain(forName: name)
    }
    await test("reset: there is something to do only after a change; a theme, an icon and the way the windows stand are none") {
        defaults.removePersistentDomain(forName: name)
        defer { defaults.removePersistentDomain(forName: name) }
        let s = Settings(defaults: defaults), keeper = Housekeeper(settings: s, defaults: defaults), updates = UpdateController(defaults: defaults, installer: nil)
        @MainActor func isNeeded() -> Bool { FactoryReset.isNeeded(s, updates, keeper, opensAtLogin: false) }
        expect(!isNeeded(), "on the first day")
        for (index, change) in taste.enumerated() { change(s); expect(!isNeeded(), "taste \(index)"); s.reset() }
        for (index, change) in changes.enumerated() { change(s); expect(isNeeded(), "change \(index)"); s.reset(); expect(!isNeeded(), "after the reset of change \(index)") }
        keeper.planner.add(PlannedTask(action: .hide, apps: [app], date: Date().addingTimeInterval(9000)))
        expect(isNeeded(), "a rule"); keeper.planner.removeAll(); expect(!isNeeded())
        expect(FactoryReset.isNeeded(s, updates, keeper, opensAtLogin: true))
        updates.isAutomatic = false
        expect(isNeeded(), "the daily check")
    }
    await test("every name the settings are saved under is known to the reset") {
        let code = try String(contentsOf: repository.appendingPathComponent("Sources/SquareAway/Core/Settings.swift"), encoding: .utf8)
        let pattern = try NSRegularExpression(pattern: "@Published var [^\n]*?(?:forKey: |store\\([a-zA-Z]+, )\"([^\"]+)\"\\)")
        let written = Set(pattern.matches(in: code, range: NSRange(code.startIndex..., in: code)).map { String(code[Range($0.range(at: 1), in: code)!]) })
        equal(written.union(["saidWhereItIs"]), Set(Settings.names)); equal(Settings.names.count, Set(Settings.names).count)
    }
    await test("the buttons that put a key back are ready only when there is something to put back") {
        defaults.removePersistentDomain(forName: name)
        defer { defaults.removePersistentDomain(forName: name) }
        let s = Settings(defaults: defaults), keeper = Housekeeper(settings: s, defaults: defaults)
        expect(!keeper.areKeysChanged)
        for change in [{ @MainActor in s.keyStart = KeyStart(marks: UInt32(controlKey | shiftKey)) }, { @MainActor in s.keys["hide"] = nil }] { change(); expect(keeper.areKeysChanged); keeper.resetKeys(); expect(!keeper.areKeysChanged) }
        keeper.addPair()
        expect(!keeper.areKeysChanged, "a pair is no command")
    }
}

@MainActor func keyTests() async {
    let name = "com.ofkarat.squareaway.tests.keys", defaults = UserDefaults(suiteName: name)!
    @MainActor func fresh() -> Housekeeper {
        defaults.removePersistentDomain(forName: name)
        return Housekeeper(settings: Settings(defaults: defaults), defaults: defaults)
    }
    defer { defaults.removePersistentDomain(forName: name) }
    let everything = KeyStart(marks: KeyStart.signs.reduce(0) { $0 | $1.mark })

    await test("keys as they are written on the keyboard") {
        equal(KeyCombo(122, everything).text, "⌃⌥⇧⌘F1"); equal(KeyCombo(36, .standard).text, "⌃⌥⌘↩"); equal(KeyCombo.name(49), "␣")
        equal(Set(HotKeys.Command.allCases.map(\.standard) + [HotKeys.pair]).count, 6)
    }
    await test("the beginning of the shortcuts: two modifiers at least, and one of them Control or Command") {
        for marks in 0..<16 {
            let signs = KeyStart.signs.enumerated().filter { marks >> $0.offset & 1 == 1 }.map(\.element.text)
            let start = KeyStart(marks: KeyStart.signs.filter { signs.contains($0.text) }.reduce(0) { $0 | $1.mark })
            equal(start.isGood, signs.count >= 2 && (signs.contains("⌃") || signs.contains("⌘")), signs.joined())
            guard start.isGood else { continue }
            for sign in KeyStart.signs { if let new = start.turning(sign.mark) { expect(new.isGood && new != start) } else { expect(signs.contains(sign.text), "one more never hurts") } }
        }
        expect(KeyStart(marks: UInt32(controlKey | optionKey)).turning(UInt32(controlKey)) == nil)
    }
    await test("the same key does only one thing: the last choice counts, and the plate says from whom it was taken") {
        let keeper = fresh(), settings = keeper.settings
        Loc.apply(.en)
        defer { Loc.apply(.system) }
        keeper.setKey(HotKeys.Command.hide.standard, for: "swap")
        equal(settings.keys["swap"], HotKeys.Command.hide.standard); expect(settings.keys["hide"] == nil); equal(settings.keys.count, 4)
        equal(keeper.notices.notice?.text, "⌃⌥⌘H was taken: “\(HotKeys.Command.hide.title)”. Now it works here"); equal(keeper.notices.notice?.isTrouble, false)
        keeper.setKey(nil, for: "swap"); expect(settings.keys["swap"] == nil); equal(settings.keys["arrange"], HotKeys.Command.arrange.standard)
        keeper.resetKeys(); equal(settings.keys, Dictionary(uniqueKeysWithValues: HotKeys.Command.allCases.map { ($0.rawValue, $0.standard) }))
        keeper.addPair(); keeper.addPair()
        equal(settings.pairs.map { settings.keys[$0.id.uuidString] }, [HotKeys.pair, nil], "only the first pair has a key at once"); equal(settings.pairs.map { keeper.standardKey($0.id.uuidString) }, [HotKeys.pair, nil])
        settings.pairs[0].first = AppRef(id: "mail", name: "Mail")
        keeper.setKey(HotKeys.pair, for: "arrange"); equal(keeper.notices.notice?.text, "⌃⌥⌘D was taken: “Mail”. Now it works here"); expect(settings.keys[settings.pairs[0].id.uuidString] == nil)
    }
    await test("a key that somebody holds already, or macOS itself: the plate says so, and the old one stays") {
        let keeper = fresh(), settings = keeper.settings, rare = KeyCombo(UInt32(kVK_F19), everything)
        settings.keyStart = everything
        expect(!HotKeys.isTaken(rare))
        var key: EventHotKeyRef?
        equal(RegisterEventHotKey(rare.key, rare.modifiers, EventHotKeyID(signature: 1, id: 1), GetEventDispatcherTarget(), 0, &key), noErr)
        keeper.setKey(rare.key, for: "hide")
        equal(settings.keys["hide"], HotKeys.Command.hide.standard); equal(keeper.notices.notice?.isTrouble, true); expect(keeper.notices.notice?.text.contains(rare.text) == true)
        if let key { UnregisterEventHotKey(key) }
        keeper.setKey(rare.key, for: "hide"); equal(settings.keys["hide"], rare.key, "free again")
        // Which ones macOS keeps, is a matter of its settings.
        for taken in HotKeys.system() where KeyStart(marks: taken.modifiers).isGood {
            settings.keyStart = KeyStart(marks: taken.modifiers)
            keeper.notices.hide()
            keeper.setKey(taken.key, for: "swap")
            equal(settings.keys["swap"], HotKeys.Command.swap.standard, taken.text); equal(keeper.notices.notice?.isTrouble, true)
        }
    }
    await test("the sounds begin and end in silence, are not too loud and do not click") {
        for sound in Sounds.Sound.allCases {
            let samples = Sounds.samples(sound), peak = samples.map(abs).max() ?? 0
            expect((0.4...0.75).contains(peak), "\(sound): \(peak)"); expect(abs(samples[0]) < 0.01); equal(samples.last ?? 1, 0); expect(samples.suffix(40).allSatisfy { abs($0) < 0.01 }); expect(samples.count < 60_000)
            expect(zip(samples, samples.dropFirst()).allSatisfy { abs($0 - $1) < 0.2 }, "\(sound) clicks")
        }
        let bell = Sounds.samples(.bell)
        equal(bell.count, 55_125, "1.25 seconds"); expect(abs((bell.map(abs).max() ?? 0) - 0.53) < 0.01)
    }
    await test("every event has a sound of its own or none") {
        equal(SoundEvent.allCases.map(\.standard), [.blocks, .broom, nil, nil])
    }
}

private struct Choice: Equatable {
    let value: any Equatable

    static func == (one: Choice, other: Choice) -> Bool {
        func isSame<Value: Equatable>(_ value: Value) -> Bool { value == other.value as? Value }
        return isSame(one.value)
    }
}
