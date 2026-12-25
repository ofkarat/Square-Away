// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

@MainActor func storeTests() async {
    func many(_ count: Int) -> DSStore {
        var store = DSStore()
        for index in 0..<count {
            store.records.append(.init(name: "Папка \(index), длинное имя 🗂", code: "GRP0", value: .text("Kind")))
            store.records.append(.init(name: "Папка \(index), длинное имя 🗂", code: "Iloc", value: .data(Data(repeating: UInt8(index % 256), count: 16))))
        }
        return store
    }

    await test("a file is written and read back, from none to thousands of records") {
        for count in [0, 1, 20, 40, 400, 5000] {
            let store = many(count), back = try DSStore(store.encoded())
            equal(back.records, store.records.sorted(by: DSStore.isBefore), "\(count)")
            expect(back.isSound, "\(count): the tree")
        }
    }
    await test("every kind of value") {
        let store = DSStore(records: [.init(name: "a", code: "aaaa", value: .bool(true)), .init(name: "b", code: "bbbb", value: .long(7)), .init(name: "c", code: "cccc", value: .short(9)),
                                      .init(name: "d", code: "dddd", value: .type(0x69636E76)), .init(name: "e", code: "eeee", value: .complex(1 << 40)), .init(name: "f", code: "ffff", value: .date(1 << 50)),
                                      .init(name: "g", code: "gggg", value: .text("Привет 🙂")), .init(name: "h", code: "hhhh", value: .data(Data([1, 2, 3])))])
        equal(try DSStore(store.encoded()).records, store.records)
    }
    await test("damaged files are refused, not guessed at") {
        let good = try many(50).encoded()
        for bad in [Data(), Data([0, 0, 0, 1]), Data(repeating: 0xFF, count: 9000), good.prefix(200), good.prefix(good.count / 2)] {
            var isRefused = false
            do { _ = try DSStore(Data(bad)) } catch { isRefused = true }
            expect(isRefused, "\(bad.count) bytes")
        }
    }
    await test("a view is given once, and what else is known about a folder stays") {
        let icons = try PropertyListSerialization.data(fromPropertyList: ["arrangeBy": "none", "iconSize": 64.0] as [String: Any], format: .binary, options: 0)
        var store = DSStore(records: [.init(name: "A", code: "icvp", value: .data(icons)), .init(name: "A", code: "cmmt", value: .text("a note")), .init(name: "B", code: "GRP0", value: .text("None"))])
        expect(store.setView(FolderView(group: .kind, sort: .name), for: ["A", "B"]), "the first time")
        expect(!store.setView(FolderView(group: .kind, sort: .name), for: ["A", "B"]), "the second time")
        equal(store.records.filter { $0.code == "GRP0" }.map(\.value), [.text("Kind"), .text("Kind")])
        expect(store.records.contains(.init(name: "A", code: "cmmt", value: .text("a note"))))
        expect(store.setView(nil, for: ["A", "C"]), "no groups any more"); expect(!store.setView(nil, for: ["A", "C"]))
        equal(store.records.filter { $0.code == "GRP0" }.map(\.name), ["B"]); expect(store.records.contains(.init(name: "A", code: "cmmt", value: .text("a note"))))
        guard case .data(let data)? = store.records.first(where: { $0.code == "icvp" })?.value else { return expect(false, "icvp") }
        let list = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        equal(list?["arrangeBy"] as? String, "name"); equal(list?["iconSize"] as? Double, 64)
    }
}

@MainActor func folderTests() async {
    let top = testRoot.appendingPathComponent("Folders").path
    func make(_ paths: [String]) throws {
        for old in [top, testRoot.path + "/.DS_Store"] { try? FileManager.default.removeItem(atPath: old) }
        for path in paths { try FileManager.default.createDirectory(atPath: top + "/" + path, withIntermediateDirectories: true) }
    }
    func steps(_ walk: FolderWalk) -> [FolderWalk.Step] {
        var all: [FolderWalk.Step] = []
        walk.walk([top]) { all += $0; return true }
        return all
    }

    await test("what Finder does not show stays alone") {
        try make(["A/B", "A/.hidden/C", "Program.app/Contents", "$RECYCLE.BIN/D", "Guarded/F"])
        var walk = FolderWalk(view: FolderView(), skipped: [top + "/Guarded"])
        walk.isPackage = { $0.hasSuffix(".app") }
        let names = Set(steps(walk).flatMap { step in step.names.map { step.folder + "/" + $0 } })
        equal(names, [top, top + "/A", top + "/A/B"])
    }
    await test("the view of a folder is kept by the one above it, or by the folder itself where nobody may write above") {
        try make(["Users/Home/Notes"])
        func views(_ folder: String) -> [FolderWalk.Step] {
            var all: [FolderWalk.Step] = []
            FolderWalk(view: FolderView()).walk([folder]) { all += $0; return true }
            return all
        }
        let home = top + "/Users/Home"
        equal(views(home), [.init(folder: top + "/Users", names: ["Home"], view: FolderView()), .init(folder: home, names: ["Notes"], view: FolderView())])
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: top + "/Users")
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: top + "/Users") }
        equal(views(home), [.init(folder: home, names: [".", "Notes"], view: FolderView())])
    }
    await test("a folder with a view of its own, and the nearest one counts") {
        try make(["Own/Inside/Deep", "Other"])
        let first = FolderView(group: .none, sort: .size), second = FolderView(group: .tags, sort: .added)
        let walk = FolderWalk(view: FolderView(), rules: [.init(path: top + "/Own", view: first), .init(path: top + "/Own/Inside/Deep", view: second)])
        let all = steps(walk)
        func view(_ folder: String, _ name: String) -> FolderView? { all.first { $0.folder == top + folder && $0.names.contains(name) }?.view }
        equal(view("", "Own"), first); equal(view("/Own", "Inside"), first); equal(view("/Own/Inside", "Deep"), second); equal(view("", "Other"), FolderView())
    }
    await test("a folder with a view of its own outside of the chosen places: the one above keeps it") {
        try make(["Hidden/Own/Inside", "Hidden/Other"])
        let own = FolderView(group: .none, sort: .size), path = top + "/Hidden/Own"
        let walk = FolderWalk(view: FolderView(), rules: [.init(path: path, view: own)], skipped: [top + "/Hidden"])
        var all: [FolderWalk.Step] = []
        walk.walk([top, path]) { all += $0; return true }
        expect(all.contains(.init(folder: top + "/Hidden", names: ["Own"], view: own))); expect(all.contains(.init(folder: path, names: ["Inside"], view: own)))
        expect(!all.contains { $0.names.contains("Other") || $0.names.contains("Hidden") })
        // On the way of the walk it is met only once.
        var met: [String] = []
        FolderWalk(view: FolderView(), rules: walk.rules).walk([top, path]) { met += $0.flatMap { step in step.names.map { step.folder + "/" + $0 } }; return true }
        equal(met.count, Set(met).count); equal(met.filter { $0 == path }.count, 1)
    }
    await test("Git projects are tidied down to the deepest folder, with node_modules and the projects inside") {
        try make(["Project/.git/hooks", "Project/Sources/Deep/Deeper", "Project/node_modules/Part/lib", "Project/Inner/.git", "Project/Inner/Sources", "Project/.build/Cache", "Project/Thing.app/Contents", "Notes"])
        var walk = FolderWalk(view: FolderView()), projects: [String] = [], all: [FolderWalk.Step] = []
        walk.isPackage = { $0.hasSuffix(".app") }
        walk.walk([top], project: { projects.append($0); expect(!$1) }) { all += $0; return true }
        equal(Set(projects), [top + "/Project", top + "/Project/Inner"]); expect(all.allSatisfy { $0.view != nil })
        equal(Set(all.flatMap { step in step.names.map { step.folder + "/" + $0 } }), Set(["", "/Notes", "/Project", "/Project/Sources", "/Project/Sources/Deep", "/Project/Sources/Deep/Deeper", "/Project/node_modules", "/Project/node_modules/Part",
                                                                                           "/Project/node_modules/Part/lib", "/Project/Inner", "/Project/Inner/Sources"].map { top + $0 }), "neither hidden folders nor packages")
    }
    await test("a project that keeps files of Finder in Git itself is left alone, with everything in it") {
        try make(["Project/.git", "Project/Sources/Deep", "Project/Inner/.git", "Project/Inner/Sources", "Other/.git", "Other/Sources"])
        try Data("DIRC Sources/.DS_Store".utf8).write(to: URL(fileURLWithPath: top + "/Project/.git/index"))
        for isOn in [true, false] {
            var projects: [String] = [], all: [FolderWalk.Step] = []
            FolderWalk(view: FolderView(), projects: isOn).walk([top], project: { projects.append($0); equal($1, !isOn || $0 == top + "/Project") }) { all += $0; return true }
            expect(!all.contains { $0.folder.hasPrefix(top + "/Project") }); equal(all.contains { $0.folder == top + "/Other" }, isOn)
            equal(projects, [top + "/Other", top + "/Project"])
            equal(all.first { $0.folder == top && $0.view == nil }?.names.sorted(), isOn ? ["Project"] : ["Other", "Project"], "its own folder has no groups either")
        }
        // Not even a folder in it that has a view of its own.
        let walk = FolderWalk(view: FolderView(), rules: [.init(path: top + "/Project/Sources/Deep", view: FolderView(group: .none, sort: .size))])
        var all: [FolderWalk.Step] = []
        walk.walk([top + "/Project/Sources/Deep"]) { all += $0; return true }
        equal(all, [])
    }
    await test("switched off: a Git project has no groups, neither inside nor its own folder, and the files of Finder in it are found") {
        try make(["Project/.git", "Project/Sources/Deep", "Project/node_modules/Part", "Notes/Old"])
        for folder in ["", "/Project", "/Project/Sources/Deep", "/Project/node_modules/Part", "/Notes"] { try Data("x".utf8).write(to: URL(fileURLWithPath: top + folder + "/.DS_Store")) }
        var projects: [String] = [], all: [FolderWalk.Step] = []
        var walk = FolderWalk(view: FolderView(), projects: false)
        walk.walk([top], project: { projects.append($0); expect($1) }) { all += $0; return true }
        equal(projects, [top + "/Project"])
        expect(!all.contains { $0.folder.hasPrefix(top + "/Project") }); expect(all.contains { $0.folder == top + "/Notes" })
        expect(all.contains(.init(folder: top, names: ["Project"], view: nil)) && all.contains(.init(folder: top, names: ["Notes"], view: FolderView())))
        // What has been written before goes away, and where nothing is there is nothing to do.
        try FileManager.default.removeItem(atPath: top + "/.DS_Store")
        let step = FolderWalk.Step(folder: top, names: ["Project"], view: nil)
        expect(!FolderKeeper.needsChange(step)); expect(try !FolderKeeper.apply(step, nil)); expect(!FileManager.default.fileExists(atPath: top + "/.DS_Store"))
        _ = try FolderKeeper.apply(.init(folder: top, names: ["Notes", "Project"], view: FolderView()), nil)
        expect(FolderKeeper.needsChange(step)); expect(try FolderKeeper.apply(step, nil)); expect(!FolderKeeper.needsChange(step))
        equal(try DSStore(Data(contentsOf: URL(fileURLWithPath: top + "/.DS_Store"))).records.filter { $0.code == "GRP0" }.map(\.name), ["Notes"])
        // Somebody has chosen a view for the very folder of the project.
        let own = FolderView(group: .none, sort: .size)
        walk.rules = [.init(path: top + "/Project", view: own)]
        all = []
        walk.walk([top, top + "/Project"]) { all += $0; return true }
        expect(all.contains(.init(folder: top, names: ["Project"], view: own))); expect(!all.contains { $0.folder.hasPrefix(top + "/Project") || $0.view == nil })
        equal(Set(Project.strays(in: top + "/Project")), Set(["", "/Sources/Deep", "/node_modules/Part"].map { top + "/Project" + $0 + "/.DS_Store" }))
        equal(Project.around(top + "/Project"), nil); equal(Project.around(top + "/Project/Sources/Deep"), top + "/Project")
    }
    await test("files of Finder that Git looks after stay, in projects inside a project too") {
        try make(["Project/.git/modules/Part", "Project/Part/Deep", "Project/Other"])
        func file(_ path: String, _ text: String = "x") throws { try Data(text.utf8).write(to: URL(fileURLWithPath: top + "/Project/" + path)) }
        for folder in ["", "Part/", "Part/Deep/", "Other/"] { try file(folder + ".DS_Store") }
        try file("Part/.git", "gitdir: ../.git/modules/Part\n")
        equal(Project.strays(in: top + "/Project").count, 4)
        try file(".git/modules/Part/index", "DIRC Deep/.DS_Store")
        equal(Set(Project.strays(in: top + "/Project")), [top + "/Project/.DS_Store", top + "/Project/Other/.DS_Store"], "kept on purpose in the inner one")
        try file(".git/index", "DIRC .DS_Store")
        equal(Project.strays(in: top + "/Project"), [])
    }
    await test("no folder is forgotten, however deep it lies") {
        try make(["1/2/3/4/5/6/7/8/9/10/11/12", "1/2/Side/Deep", "Project/.git", "Project/Sources/Deep", "Empty"])
        let walk = FolderWalk(view: FolderView()), first = steps(walk)
        expect(first.allSatisfy { FolderKeeper.needsChange($0) }, "a folder without a file is not in order yet")
        expect(!FileManager.default.fileExists(atPath: top + "/.DS_Store"), "looking writes nothing")
        for step in first { expect(try FolderKeeper.apply(step, nil)) }
        // Every folder Finder shows has its view in the folder above, in the project too.
        let all = (FileManager.default.enumerator(atPath: top)?.allObjects as? [String] ?? []).filter { path in
            var isFolder: ObjCBool = false
            return FileManager.default.fileExists(atPath: top + "/" + path, isDirectory: &isFolder) && isFolder.boolValue && !path.contains(".git")
        }
        for path in all {
            let above = ((top + "/" + path) as NSString).deletingLastPathComponent, name = (path as NSString).lastPathComponent
            let store = FileManager.default.contents(atPath: above + "/.DS_Store").flatMap { try? DSStore($0) }
            let isGrouped = store?.records.contains { $0.name == name && $0.code == "GRP0" && $0.value == .text("Kind") } ?? false
            expect(isGrouped, path)
        }
        equal(all.count, 18)
        expect(!steps(walk).contains { FolderKeeper.needsChange($0) }, "the second time there is nothing to do")
    }
    await test("the choice of the places: what older versions have saved is understood") {
        let old = try JSONDecoder().decode(FolderPlaces.self, from: Data(#"{"home":true,"iCloud":false,"applications":true,"disks":true,"library":true,"createsFiles":false,"cleansProjects":true}"#.utf8))
        expect(old.home && !old.iCloud && !old.library && old.projects, "the choices of version 2.0")
        var new = FolderPlaces()
        new.library = true
        new.projects = false
        equal(try JSONDecoder().decode(FolderPlaces.self, from: JSONEncoder().encode(new)), new)
        expect(try JSONDecoder().decode(FolderPlaces.self, from: Data(#"{"home":true,"projects":false}"#.utf8)).projects, "up to version 3.2 this meant something else")
    }
    await test("files taken out of a project can be put back") {
        try make(["Project/.git"])
        let file = top + "/Project/.DS_Store"
        try Data("old".utf8).write(to: URL(fileURLWithPath: file))
        let backup = FolderBackup(folder: testRoot.appendingPathComponent("Strays")), writer = try backup.begin()
        for stray in Project.strays(in: top + "/Project") { try FolderKeeper.remove(stray, writer) }
        writer.finish()
        expect(!FileManager.default.fileExists(atPath: file))
        equal(backup.restore { _ in }, 1)
        equal(try Data(contentsOf: URL(fileURLWithPath: file)), Data("old".utf8))
    }
    await test("tidied, and put back exactly as it was") {
        try make(["A/B", "C"])
        let old = try DSStore(records: [.init(name: "A", code: "GRP0", value: .text("None"))]).encoded()
        try old.write(to: URL(fileURLWithPath: top + "/.DS_Store"))
        let backup = FolderBackup(folder: testRoot.appendingPathComponent("Backup")), writer = try backup.begin()
        for step in steps(FolderWalk(view: FolderView())) { _ = try FolderKeeper.apply(step, writer) }
        writer.finish()
        for (folder, name) in [("", "A"), ("", "C"), ("/A", "B")] {
            let store = try DSStore(Data(contentsOf: URL(fileURLWithPath: top + folder + "/.DS_Store")))
            expect(store.records.contains(.init(name: name, code: "GRP0", value: .text("Kind"))), folder + "/" + name)
        }
        equal(backup.restore { _ in }, 3)
        equal(try Data(contentsOf: URL(fileURLWithPath: top + "/.DS_Store")), old)
        for folder in [top + "/A", testRoot.path] { expect(!FileManager.default.fileExists(atPath: folder + "/.DS_Store"), "there was none") }
    }
}

@MainActor func gitListTests() async {
    let files = FileManager.default, home = testRoot.appendingPathComponent("Home").path, ignore = home + "/.config/git/ignore"
    let line = "# Files of Finder, added by Square Away\n.DS_Store\n"
    func fresh(_ texts: [String: String] = [:]) throws {
        try? files.removeItem(atPath: home)
        try files.createDirectory(atPath: home, withIntermediateDirectories: true)
        for (path, text) in texts {
            try files.createDirectory(atPath: ((home + path) as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            try Data(text.utf8).write(to: URL(fileURLWithPath: home + path))
        }
    }
    func text(_ path: String) -> String? { files.contents(atPath: path).map { String(decoding: $0, as: UTF8.self) } }

    await test("the list of Git: without one it is made, and goes away again with its folders") {
        try fresh()
        let addition = try GitList(home: home).add()
        equal(text(ignore), line); equal(addition?.isNew, true)
        expect(try GitList(home: home).add() == nil, "once is enough")
        GitList.takeBack(addition!)
        expect(!files.fileExists(atPath: home + "/.config"))
        try fresh(["/.config/other": "x"])
        GitList.takeBack(try GitList(home: home).add()!)
        equal(try files.contentsOfDirectory(atPath: home + "/.config"), ["other"], "somebody else's folder stays")
    }
    await test("the list of Git: everything else in the file stays as it is, byte for byte") {
        for old in ["*.log\n", "*.log", "# mine\r\nbuild/\r\n", "\n\n", "Привет/*\nsub/.DS_Store\n#.DS_Store"] {
            try fresh(["/.config/git/ignore": old])
            let addition = try GitList(home: home).add()
            equal(text(ignore), old + (old.utf8.last == 10 ? "" : "\n") + line); equal(addition?.isNew, false)
            GitList.takeBack(addition!)
            equal(text(ignore), old)
        }
        for old in [".DS_Store", "a\n  .DS_Store  \nb\n", "a\r\n.DS_Store\r\n"] {
            try fresh(["/.config/git/ignore": old])
            expect(try GitList(home: home).add() == nil, "it is there already"); equal(text(ignore), old)
        }
    }
    await test("the list of Git: where the settings of Git say, and the last word counts") {
        try fresh(["/.config/git/config": "[user]\n\tname = x\n[core]\n\texcludesFile = ~/first\n"])
        equal(GitList(home: home).file, home + "/first")
        try Data("[Core] ; mine\n  autocrlf = input\n  EXCLUDESFILE = \"~/second list\" # here\n[alias]\n\texcludesfile = no\n".utf8).write(to: URL(fileURLWithPath: home + "/.gitconfig"))
        equal(GitList(home: home).file, home + "/second list")
        let addition = try GitList(home: home).add()
        equal(text(home + "/second list"), line); expect(!files.fileExists(atPath: ignore))
        GitList.takeBack(addition!)
        expect(!files.fileExists(atPath: home + "/second list"))
        for (settings, file) in ["[core]\nexcludesfile=/a/b\n[core \"x\"]\nexcludesfile=/c": "/a/b", "[core] excludesfile = /one line": "/one line", "[core]\nexcludesfile = /a\n[core]\nexcludesfile = /b": "/b", "[core]\n# excludesfile = /a": nil, "[user]\nexcludesfile = /a": nil] as [String: String?] {
            equal(GitList.excludesFile(in: settings), file, settings)
        }
    }
    await test("the list of Git: it cannot be written, and nothing has changed") {
        try fresh(["/.config/git/ignore": "a\n"])
        try files.setAttributes([.posixPermissions: 0o444], ofItemAtPath: ignore)
        var isRefused = false
        do { _ = try GitList(home: home).add() } catch { isRefused = true }
        expect(isRefused); equal(text(ignore), "a\n")
        try fresh(["/.config/other": "x"])
        try files.setAttributes([.posixPermissions: 0o555], ofItemAtPath: home + "/.config")
        defer { try? files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: home + "/.config") }
        isRefused = false
        do { _ = try GitList(home: home).add() } catch { isRefused = true }
        expect(isRefused); equal(try files.contentsOfDirectory(atPath: home + "/.config"), ["other"])
        // Then the projects are left alone, and the answer says so.
        var report = FolderKeeper.Report(folders: 5, changed: 5)
        let calm = FoldersBar.text(.done(report))
        report.sparesProjects = true
        equal(FoldersBar.text(.done(report)), calm + ". " + L("I could not add the line to the list of Git, so I left the projects alone")); expect(FolderKeeper.Outcome.done(report).isTrouble)
    }
    await test("the list of Git: what the user has written meanwhile stays, a link stays a link") {
        try fresh(["/.config/git/ignore": "a"])
        let addition = try GitList(home: home).add()!
        try (text(ignore)! + "b\n").write(toFile: ignore, atomically: false, encoding: .utf8)
        GitList.takeBack(addition); equal(text(ignore), "a\nb\n")
        GitList.takeBack(addition); equal(text(ignore), "a\nb\n", "it is gone already")
        try fresh(["/dotfiles/ignore": "a\n"])
        try files.createDirectory(atPath: home + "/.config/git", withIntermediateDirectories: true)
        try files.createSymbolicLink(atPath: ignore, withDestinationPath: home + "/dotfiles/ignore")
        let linked = try GitList(home: home).add()!
        equal(text(home + "/dotfiles/ignore"), "a\n" + line); equal(try files.destinationOfSymbolicLink(atPath: ignore), home + "/dotfiles/ignore")
        GitList.takeBack(linked); equal(text(home + "/dotfiles/ignore"), "a\n")
    }
    await test("\"Put back as it was\" returns the files and takes the line back, but only one of its own") {
        for isOwn in [true, false] {
            try fresh(isOwn ? [:] : ["/.config/git/ignore": line])
            try files.createDirectory(atPath: home + "/Project/.git", withIntermediateDirectories: true)
            try files.createDirectory(atPath: home + "/Project/Sources", withIntermediateDirectories: true)
            let addition = try GitList(home: home).add(), backup = FolderBackup(folder: testRoot.appendingPathComponent("Git backup")), writer = try backup.begin()
            if let addition { try backup.add(addition) }
            FolderWalk(view: FolderView()).walk([home + "/Project"]) { steps in
                for step in steps { _ = try? FolderKeeper.apply(step, writer) }
                return true
            }
            writer.finish()
            expect(files.fileExists(atPath: home + "/Project/.DS_Store")); equal(text(ignore), line)
            equal(backup.restore { _ in }, 2)
            expect(!files.fileExists(atPath: home + "/Project/.DS_Store") && !files.fileExists(atPath: home + "/.DS_Store")); equal(text(ignore), isOwn ? nil : line)
        }
    }
}
