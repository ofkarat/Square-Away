// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

@MainActor func removalTests() async {
    let place = testRoot.appendingPathComponent("Removal"), home = place.appendingPathComponent("Home"), disk = place.appendingPathComponent("Disk")
    func app(_ id: String, _ name: String, parts: [String] = [], words: [String] = [], groups: Set<String> = []) -> AppTraits {
        AppTraits(url: disk.appendingPathComponent("Applications/\(name).app"), id: id, name: name, parts: parts, words: words, groups: groups)
    }
    func make(_ paths: [String]) throws {
        try? FileManager.default.removeItem(at: place)
        for path in paths {
            let url = place.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if path.hasSuffix("/") { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) } else { try Data("x".utf8).write(to: url) }
        }
    }
    func find(_ own: AppTraits, _ others: [AppTraits]) -> [Trace] {
        var finder = TraceFinder(own, others: others)
        finder.home = home
        finder.root = disk
        return finder.find()
    }
    /// The paths from "Library" on.
    func short(_ traces: [Trace]) -> Set<String> { Set(traces.map { String($0.url.path.dropFirst(($0.url.path.hasPrefix(home.path) ? home : disk).path.count + 1)) }) }

    await test("everything a program has left, and nothing that belongs to another one") {
        let mine = ["Preferences/com.example.Globe.plist", "Application Support/Globe/", "Application Support/Example/Globe/", "Caches/com.example.globe.ShipIt/", "Caches/globe-updater/", "Logs/Globe.log",
                    "LaunchAgents/com.odd.name.plist", "Logs/DiagnosticReports/Globe-2026-12-01-101500.ips", "Saved Application State/com.example.Globe.savedState/"]
        let foreign = ["Preferences/com.example.Globe.Pro.plist", "Application Support/Globetrotter/", "Application Support/Example/Shared/", "Caches/com.example/", "LaunchAgents/com.other.plist",
                       "Logs/DiagnosticReports/Globetrotter-2026-12-01-101500.ips", "Containers/com.example.Globe.Pro/", "Application Support/com.apple.Globe/"]
        try make(["Disk/Applications/Globe.app/", "Disk/Library/LaunchDaemons/com.example.Globe.Helper.plist", "Disk/Library/PrivilegedHelperTools/com.example.Globe.Helper", "Home/Library/Containers/com.example.Globe.Widget/",
                  "Home/Library/Group Containers/ABCDE12345.com.example.suite/", "Home/Library/Application Support/Globe Updates/"] + (mine + foreign).map { "Home/Library/" + $0 })
        let own = app("com.example.Globe", "Globe", parts: ["com.example.Globe.Widget", "com.example.Globe.Helper", "org.sparkle-project.Sparkle"], groups: ["ABCDE12345.com.example.suite"])
        try PropertyListSerialization.data(fromPropertyList: ["ProgramArguments": [own.url.path + "/Contents/MacOS/Agent"]], format: .xml, options: 0).write(to: home.appendingPathComponent("Library/LaunchAgents/com.odd.name.plist"))
        let found = find(own, [app("com.example.Globe.Pro", "Globe Pro", groups: ["ABCDE12345.com.example.suite"]), app("com.other", "Other")])
        equal(short(found.filter(\.isSure)), Set(mine.map { "Library/" + ($0.hasSuffix("/") ? String($0.dropLast()) : $0) } + ["Applications/Globe.app", "Library/LaunchDaemons/com.example.Globe.Helper.plist", "Library/PrivilegedHelperTools/com.example.Globe.Helper"]))
        equal(short(found.filter(\.isGuarded)), ["Library/Containers/com.example.Globe.Widget", "Library/Group Containers/ABCDE12345.com.example.suite"])
        equal(short(found.filter(\.isGuess)), ["Library/Application Support/Globe Updates"], "only the user can tell")
        equal(found.first { !$0.users.isEmpty }?.users, ["Globe Pro"]); equal(found.filter { !$0.users.isEmpty }.count, 1)
        equal(found.first?.kind, .program); expect(found.filter { !$0.isGuarded }.allSatisfy { $0.size != nil })
    }
    await test("another copy of the same program: nothing of it is chosen by itself") {
        try make(["Disk/Applications/Globe.app/", "Home/Library/Preferences/com.example.Globe.plist"])
        let found = find(app("com.example.Globe", "Globe"), [app("com.example.Globe", "Globe 2")])
        equal(short(found.filter(\.isSure)), ["Applications/Globe.app"]); equal(found.count, 2)
    }
    await test("which names tell something") {
        for name in ["app", "Music", "helper", "Google", "tv", "ab"] { expect(!AppTraits.isTelling(name.lowercased()), name) }
        for name in ["iina", "telegram", "vlc"] { expect(AppTraits.isTelling(name), name) }
        let dolphin = app("com.ru.dolphin.anty", "Dolphin Anty")
        expect(dolphin.isNamed("dolphin_anty")); expect(dolphin.isNamed("Dolphin-Anty")); expect(!dolphin.isNamed("Dolphin")); expect(dolphin.resembles("Anty"))
        let telegram = app("ru.keepcoder.Telegram", "Telegram")
        expect(telegram.resembles("Telegram Updates")); expect(!telegram.isNamed("Telegram Updates")); expect(!telegram.resembles("Telegraph"))
        expect(!app("com.spotify.client", "Spotify").resembles("client"), "too common")
        let chrome = app("com.google.Chrome", "Google Chrome")
        expect(chrome.owns(file: "com.google.Chrome.plist", others: [])); expect(!chrome.owns(file: "com.google.Chrome.canary.plist", others: ["com.google.Chrome.canary"])); expect(!chrome.owns(file: "com.google.Chromecast.plist", others: []))
    }
    await test("the name a program made with Electron gives to its folders") {
        let app = place.appendingPathComponent("Boat.app"), resources = app.appendingPathComponent("Contents/Resources")
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        let package = Data(#"{"name": "little_boat"}"#.utf8), main = Data("0123456789".utf8)
        var list = try JSONSerialization.data(withJSONObject: ["files": ["main.js": ["size": main.count, "offset": "0"], "package.json": ["size": package.count, "offset": String(main.count)]] as [String: Any]])
        let length = list.count
        while list.count % 4 != 0 { list.append(0) }
        func number(_ value: Int) -> Data { withUnsafeBytes(of: UInt32(value).littleEndian) { Data($0) } }
        try (number(4) + number(list.count + 8) + number(list.count + 4) + number(length) + list + main + package).write(to: resources.appendingPathComponent("app.asar"))
        equal(ElectronApp.names(app), ["little_boat"])
        try "owner: karat\nupdaterCacheDirName: 'little-boat-updater'\n".write(to: resources.appendingPathComponent("app-update.yml"), atomically: true, encoding: .utf8)
        equal(ElectronApp.names(app), ["little_boat", "little-boat-updater"])
        try Data("damaged".utf8).write(to: resources.appendingPathComponent("app.asar"))
        equal(ElectronApp.names(app), ["little-boat-updater"])
    }
    await test("programs of macOS stay") {
        func installed(_ id: String, _ path: String) -> InstalledApp { InstalledApp(id: id, name: "", url: URL(fileURLWithPath: path)) }
        expect(!Remover.isRemovable(installed("com.apple.TextEdit", "/System/Applications/TextEdit.app")))
        expect(!Remover.isRemovable(installed(AppsKeeper.finder, "/tmp"))); expect(!Remover.isRemovable(installed(AppsKeeper.own, "/tmp")), "not me either")
        expect(!Remover.isRemovable(installed("com.example.gone", "/Applications/Not there.app")))
    }
}
