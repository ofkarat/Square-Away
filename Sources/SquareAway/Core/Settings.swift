// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit
import Combine

/// The themes, in the order they are shown in. A new one needs a case here, a name and its colors in Palette.
enum AppTheme: String, CaseIterable {
    case blueprint, light, dark, zen, ship

    var isDark: Bool { self != .light && self != .zen }
}

/// In the order of the themes they go with.
enum AppIcon: String, CaseIterable { case blueprint, paper, graphite, zen, ship }

/// What the red button of the window does, in the order of the settings.
enum CloseAction: String, CaseIterable {
    /// The icon stays in the Dock with its dot, as with most programs.
    case dock
    /// The icon leaves the Dock, and the app waits in the menu bar.
    case menuBar
    case quit
}

/// User settings, saved as soon as they change.
@MainActor
final class Settings: ObservableObject {
    private let defaults: UserDefaults

    // MARK: Look

    @Published var theme: AppTheme { didSet { defaults.set(theme.rawValue, forKey: "theme") } }
    /// One theme by day and another by night, together with macOS.
    @Published var followsSystem: Bool { didSet { defaults.set(followsSystem, forKey: "followsSystem") } }
    @Published var dayTheme: AppTheme { didSet { defaults.set(dayTheme.rawValue, forKey: "dayTheme") } }
    @Published var nightTheme: AppTheme { didSet { defaults.set(nightTheme.rawValue, forKey: "nightTheme") } }
    /// The look of macOS now; it is not saved.
    @Published var isSystemDark = false
    @Published var language: AppLanguage { didSet { defaults.set(language.rawValue, forKey: "language"); Loc.apply(language) } }
    @Published var icon: AppIcon { didSet { defaults.set(icon.rawValue, forKey: "icon") } }
    @Published var showsInMenuBar: Bool { didSet { defaults.set(showsInMenuBar, forKey: "menuBar") } }
    /// What the panel of the menu bar consists of.
    @Published var panel: PanelLayout { didSet { store(panel, "panel") } }
    @Published var closing: CloseAction { didSet { defaults.set(closing.rawValue, forKey: "closing") } }
    @Published var playsSounds: Bool { didSet { defaults.set(playsSounds, forKey: "sounds") } }
    /// Which sound belongs to what. Without an entry it is quiet.
    @Published var sounds: [SoundEvent: Sounds.Sound] { didSet { defaults.set(Dictionary(uniqueKeysWithValues: SoundEvent.allCases.map { ($0.rawValue, sounds[$0]?.rawValue ?? "") }), forKey: "soundChoices") } }
    /// Shows a plate when something long is done.
    @Published var tellsWhenDone: Bool { didSet { defaults.set(tellsWhenDone, forKey: "tells") } }

    // MARK: Keys

    @Published var usesHotKeys: Bool { didSet { defaults.set(usesHotKeys, forKey: "hotKeys") } }
    @Published var keyStart: KeyStart { didSet { defaults.set(Int(keyStart.marks), forKey: "keyStart") } }
    /// The keys of the commands, and of the sets and the pairs by their numbers. Without an entry there is none.
    @Published var keys: [String: UInt32] { didSet { store(keys, "keyCodes") } }

    // MARK: Programs

    @Published var sets: [AppSet] { didSet { store(sets, "sets") } }
    @Published var swap: QuickSwitch { didSet { store(swap, "swap") } }
    @Published var pairs: [AppPair] { didSet { store(pairs, "pairs") } }

    // MARK: Windows

    @Published var layout: WindowLayout { didSet { defaults.set(layout.rawValue, forKey: "layout") } }
    @Published var windowSize: WindowLayout.Size { didSet { store(windowSize, "windowSize") } }
    /// The space between the windows. Nil: as in macOS.
    @Published var gap: Int? { didSet { if let gap { defaults.set(gap, forKey: "gap") } else { defaults.removeObject(forKey: "gap") } } }
    /// Programs that are not among those arranged one after another. Nil: nobody has chosen yet.
    @Published var leftOut: Set<String>? { didSet { if let leftOut { store(leftOut.sorted(), "leftOut") } else { defaults.removeObject(forKey: "leftOut") } } }
    @Published var takesMinimized: Bool { didSet { defaults.set(takesMinimized, forKey: "takesMinimized") } }
    @Published var takesFullScreen: Bool { didSet { defaults.set(takesFullScreen, forKey: "takesFullScreen") } }
    /// Programs with a place of their own.
    @Published var appPlaces: [AppPlace] { didSet { store(appPlaces, "appPlaces") } }
    @Published var layouts: [SavedLayout] { didSet { store(layouts, "layouts") } }
    /// Puts the windows back when a display is connected or taken away.
    @Published var restoresLayouts: Bool { didSet { defaults.set(restoresLayouts, forKey: "restoresLayouts") } }

    // MARK: Displays

    /// Programs with a display of their own.
    @Published var homes: [AppHome] { didSet { store(homes, "homes") } }
    /// How windows stand on a connected display.
    @Published var arrival: Arrival { didSet { defaults.set(arrival.rawValue, forKey: "arrival") } }
    /// Where a film is shown that goes to full screen on the Mac. Nil: it stays there.
    @Published var film: DisplayTarget? { didSet { defaults.set(film.flatMap { try? JSONEncoder().encode($0) }, forKey: "film") } }

    // MARK: Folders

    @Published var folderView: FolderView { didSet { store(folderView, "folderView") } }
    @Published var places: FolderPlaces { didSet { store(places, "tidiedPlaces") } }
    @Published var rules: [FolderRule] { didSet { store(rules, "folderRules") } }

    /// The window was open when it was last heard of: a launch at login brings it back only then.
    var isWindowOpen: Bool {
        get { defaults.object(forKey: "windowIsOpen") as? Bool ?? true }
        set { if newValue != isWindowOpen { defaults.set(newValue, forKey: "windowIsOpen") } }
    }

    /// The first time the icon leaves the Dock, the app says where it has gone.
    var hasSaidWhereItIs: Bool {
        get { defaults.bool(forKey: "saidWhereItIs") }
        set { defaults.set(newValue, forKey: "saidWhereItIs") }
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        let saved = Saved(defaults)
        theme = saved.theme
        followsSystem = saved.followsSystem
        dayTheme = saved.dayTheme
        nightTheme = saved.nightTheme
        language = saved.language
        icon = saved.icon
        showsInMenuBar = saved.showsInMenuBar
        panel = saved.panel
        closing = saved.closing
        playsSounds = saved.playsSounds
        sounds = saved.sounds
        tellsWhenDone = saved.tellsWhenDone
        usesHotKeys = saved.usesHotKeys
        keyStart = saved.keyStart
        sets = saved.sets
        pairs = saved.pairs
        swap = saved.swap
        keys = saved.keys
        layout = saved.layout
        windowSize = saved.windowSize
        gap = saved.gap
        leftOut = saved.leftOut
        takesMinimized = saved.takesMinimized
        takesFullScreen = saved.takesFullScreen
        appPlaces = saved.appPlaces
        layouts = saved.layouts
        restoresLayouts = saved.restoresLayouts
        homes = saved.homes
        arrival = saved.arrival
        film = saved.film
        folderView = saved.folderView
        places = saved.places
        rules = saved.rules
        Loc.apply(language)
        // Up to version 3.0 every shortcut had modifiers of its own: now only its key counts.
        if let old: [String: KeyCombo] = Saved.read(defaults, "keys") { keys = Self.moved(old, HotKeys.Command.allCases.map(\.rawValue) + sets.map(\.id.uuidString)) }
        if defaults.object(forKey: "excluded") != nil { store(appPlaces, "appPlaces") }
        for key in ["keys", "excluded", "dock"] { defaults.removeObject(forKey: key) }
        // The command for the displays came with version 3.4: it gets its key, unless something else has it already.
        if defaults.object(forKey: "keyCodes") != nil, !defaults.bool(forKey: Self.knowsDisplays), !keys.values.contains(HotKeys.Command.move.standard) { keys[HotKeys.Command.move.rawValue] = HotKeys.Command.move.standard }
        defaults.set(true, forKey: Self.knowsDisplays)
    }

    private static let knowsDisplays = "knowsDisplays"

    /// Two shortcuts may have the same key now: the first in the order keeps it.
    static func moved(_ old: [String: KeyCombo], _ order: [String]) -> [String: UInt32] {
        order.reduce(into: [:]) { keys, name in if let key = old[name]?.key, !keys.values.contains(key) { keys[name] = key } }
    }

    private func store<T: Encodable>(_ value: T, _ key: String) { defaults.set(try? JSONEncoder().encode(value), forKey: key) }

    // MARK: Starting over

    /// What the user has chosen. Whether the window is open is not a choice.
    static let names = ["theme", "followsSystem", "dayTheme", "nightTheme", "language", "icon", "menuBar", "panel", "closing", "sounds", "soundChoices", "tells", "hotKeys", "keyStart", "keyCodes", "sets", "swap", "pairs",
                        "layout", "windowSize", "gap", "leftOut", "takesMinimized", "takesFullScreen", "appPlaces", "layouts", "restoresLayouts", "homes", "arrival", "film", "folderView", "tidiedPlaces", "folderRules", "saidWhereItIs"]

    /// Something that "Reset" would put back. Themes and icons are a matter of taste and do not count, and neither does the way the windows stand just now.
    var isChanged: Bool {
        let usual = Saved(nil)
        var layout = panel
        layout.theme = usual.panel.theme
        let isLookUsual = language == usual.language && showsInMenuBar == usual.showsInMenuBar && layout == usual.panel && closing == usual.closing
        let areSignalsUsual = playsSounds == usual.playsSounds && sounds == usual.sounds && tellsWhenDone == usual.tellsWhenDone
        let areKeysUsual = usesHotKeys == usual.usesHotKeys && keyStart == usual.keyStart && keys == usual.keys
        let areAppsUsual = sets == usual.sets && swap == usual.swap && pairs == usual.pairs
        let areWindowsUsual = windowSize == usual.windowSize && gap == usual.gap && leftOut == usual.leftOut && takesMinimized == usual.takesMinimized && takesFullScreen == usual.takesFullScreen
            && appPlaces == usual.appPlaces && layouts == usual.layouts && restoresLayouts == usual.restoresLayouts
        let areDisplaysUsual = homes == usual.homes && arrival == usual.arrival && film == usual.film
        let areFoldersUsual = folderView == usual.folderView && places == usual.places && rules == usual.rules
        return !(isLookUsual && areSignalsUsual && areKeysUsual && areAppsUsual && areWindowsUsual && areDisplaysUsual && areFoldersUsual)
    }

    /// Everything as on the first day, at once in all windows.
    func reset() {
        let usual = Saved(nil)
        theme = usual.theme
        followsSystem = usual.followsSystem
        dayTheme = usual.dayTheme
        nightTheme = usual.nightTheme
        language = usual.language
        icon = usual.icon
        showsInMenuBar = usual.showsInMenuBar
        panel = usual.panel
        closing = usual.closing
        playsSounds = usual.playsSounds
        sounds = usual.sounds
        tellsWhenDone = usual.tellsWhenDone
        usesHotKeys = usual.usesHotKeys
        keyStart = usual.keyStart
        sets = usual.sets
        pairs = usual.pairs
        swap = usual.swap
        keys = usual.keys
        layout = usual.layout
        windowSize = usual.windowSize
        gap = usual.gap
        leftOut = usual.leftOut
        takesMinimized = usual.takesMinimized
        takesFullScreen = usual.takesFullScreen
        appPlaces = usual.appPlaces
        layouts = usual.layouts
        restoresLayouts = usual.restoresLayouts
        homes = usual.homes
        arrival = usual.arrival
        film = usual.film
        folderView = usual.folderView
        places = usual.places
        rules = usual.rules
        Self.names.forEach(defaults.removeObject)
    }

    // MARK: Reading

    /// The theme for now.
    var shownTheme: AppTheme { followsSystem ? isSystemDark ? nightTheme : dayTheme : theme }

    var windowOptions: WindowKeeper.Options {
        let own = appPlaces.compactMap { place in place.layout.map { (place.app.id, $0) } }
        return .init(layout: layout, size: windowSize, gap: gap ?? SystemTiles.gap, isLikeSystem: gap == nil, own: Dictionary(own) { one, _ in one }, untouched: untouched, homes: Dictionary(homes.map { ($0.id, $0.display) }) { one, _ in one },
                     takesMinimized: takesMinimized, takesFullScreen: takesFullScreen)
    }

    /// Programs whose windows are neither moved nor hidden with the others.
    var untouched: Set<String> { Set(appPlaces.filter { $0.layout == nil }.map(\.id)) }

    /// The whole shortcut of a command, a set or a pair.
    func combo(_ name: String) -> KeyCombo? { keys[name].map { KeyCombo($0, keyStart) } }

    /// One shortcut does one thing: the last choice counts. Returns whose key it was.
    @discardableResult
    func setKey(_ new: UInt32?, for name: String) -> String? {
        let owner = new.flatMap { key in keys.first { $0.key != name && $0.value == key }?.key }
        var all = keys
        if let owner { all[owner] = nil }
        all[name] = new
        if all != keys { keys = all }
        return owner
    }
}

/// What is saved, and the usual value of everything that is not. Nil: a Mac that has never seen Square Away.
@MainActor
private struct Saved {
    let theme: AppTheme, followsSystem: Bool, dayTheme: AppTheme, nightTheme: AppTheme, language: AppLanguage, icon: AppIcon
    let showsInMenuBar: Bool, panel: PanelLayout, closing: CloseAction, playsSounds: Bool, sounds: [SoundEvent: Sounds.Sound], tellsWhenDone: Bool
    let usesHotKeys: Bool, keyStart: KeyStart, keys: [String: UInt32]
    let sets: [AppSet], pairs: [AppPair], swap: QuickSwitch
    let layout: WindowLayout, windowSize: WindowLayout.Size, gap: Int?, leftOut: Set<String>?, takesMinimized: Bool, takesFullScreen: Bool, appPlaces: [AppPlace], layouts: [SavedLayout], restoresLayouts: Bool
    let homes: [AppHome], arrival: Arrival, film: DisplayTarget?
    let folderView: FolderView, places: FolderPlaces, rules: [FolderRule]

    init(_ defaults: UserDefaults?) {
        func load<T: Decodable>(_ key: String) -> T? { defaults.flatMap { Self.read($0, key) } }
        func flag(_ key: String, _ usual: Bool) -> Bool { defaults?.object(forKey: key) as? Bool ?? usual }
        func choice<T: RawRepresentable>(_ key: String, _ usual: T) -> T where T.RawValue == String { defaults?.string(forKey: key).flatMap(T.init(rawValue:)) ?? usual }
        theme = choice("theme", .blueprint)
        followsSystem = flag("followsSystem", false)
        dayTheme = choice("dayTheme", .light)
        nightTheme = choice("nightTheme", .dark)
        language = choice("language", .system)
        icon = choice("icon", .blueprint)
        showsInMenuBar = flag("menuBar", true)
        panel = load("panel") ?? PanelLayout()
        closing = choice("closing", .dock)
        playsSounds = flag("sounds", true)
        let chosen = defaults?.dictionary(forKey: "soundChoices") as? [String: String]
        sounds = Dictionary(uniqueKeysWithValues: SoundEvent.allCases.compactMap { event in (chosen?[event.rawValue].map(Sounds.Sound.init) ?? event.standard).map { (event, $0) } })
        tellsWhenDone = flag("tells", true)
        usesHotKeys = flag("hotKeys", true)
        let start = (defaults?.object(forKey: "keyStart") as? Int).map { KeyStart(marks: UInt32(truncatingIfNeeded: $0)) }
        keyStart = start?.isGood == true ? start! : .standard
        sets = load("sets") ?? []
        pairs = load("pairs") ?? []
        swap = load("swap") ?? QuickSwitch()
        keys = load("keyCodes") ?? Dictionary(uniqueKeysWithValues: HotKeys.Command.allCases.map { ($0.rawValue, $0.standard) })
        layout = choice("layout", .center)
        windowSize = load("windowSize") ?? WindowLayout.Size()
        gap = (defaults?.object(forKey: "gap") as? Int).flatMap { WindowLayout.gaps.contains($0) ? $0 : nil }
        leftOut = load("leftOut")
        takesMinimized = flag("takesMinimized", false)
        takesFullScreen = flag("takesFullScreen", true)
        // Version 2.0 knew only programs that are left alone.
        appPlaces = load("appPlaces") ?? (load("excluded") as [AppRef]? ?? []).map { AppPlace(app: $0, layout: nil) }
        layouts = load("layouts") ?? []
        restoresLayouts = flag("restoresLayouts", true)
        homes = load("homes") ?? []
        arrival = choice("arrival", .fill)
        film = load("film")
        folderView = load("folderView") ?? FolderView()
        places = load("tidiedPlaces") ?? FolderPlaces()
        rules = load("folderRules") ?? []
    }

    static func read<T: Decodable>(_ defaults: UserDefaults, _ key: String) -> T? { defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }
}
