// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import SwiftUI

/// Programs, pages and files that are opened and closed together.
struct SetsTab: View {
    @ObservedObject var settings: Settings
    let keeper: Housekeeper
    @ObservedObject var apps: AppsKeeper
    @UIState private var edited: AppSet?
    /// The set that is to stay alone, while the question is open.
    @UIState private var alone: AppSet?
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 12) {
            if settings.sets.isEmpty {
                Card { EmptyNote(symbol: "square.stack.3d.up", title: L("Sets"), text: L("A set is everything you need together: apps, pages and files, for work, for studying, for the evening. One click opens it all, another one closes it.")) }
            }
            ForEach(settings.sets) { card($0) }
        }
        .sheet(item: $edited) { set in SetEditor(settings: settings, keeper: keeper, set: set, isNew: false) { edited = nil } }
        .sheet(item: $alone) { set in
            let others = keeper.others(than: set)
            Themed(settings: settings) {
                QuestionSheet(title: L("Quit all these apps?"), text: L("Those with unsaved documents will ask first: %@", Fmt.list(others.map(\.name))), action: L("Leave only it"), close: { alone = nil }) { keeper.leave(only: set) }
            }
        }
    }

    private func card(_ set: AppSet) -> some View {
        let open = set.apps.filter { apps.open.contains($0.id) }.count
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 11) {
                SetBadge(look: set.look, side: Metrics.badge)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: set.name).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                    if !set.apps.isEmpty { Text(verbatim: L("Open now: %@", "\(open)/\(set.apps.count)")).font(.system(size: 12)).foregroundStyle((set.look.hasFill ? palette.onColor : palette).secondary.color).monospacedDigit() }
                }
                Spacer(minLength: 0)
                if let keys = settings.combo(set.id.uuidString) { KeyLabel(keys: keys).padding(.trailing, 4) }
                HStack(spacing: Metrics.signGap) {
                    RowSign(symbol: "pencil", title: L("Change")) { edited = set }
                    RowSign(symbol: "trash", title: L("Delete")) { remove(set) }
                }
            }
            if !set.apps.isEmpty { IconRow(apps: set.apps, keeper: apps, side: Metrics.setIcon, most: 9).padding(.top, 12) }
            if !set.files.isEmpty || !set.pages.isEmpty { SetLabels(set: set).padding(.top, 11) }
            ButtonRow(buttons: [
                Push(title: L("Open"), isMain: true, isReady: keeper.canOpen(set)) { keeper.open(set) },
                Push(title: L("Quit"), isReady: keeper.canClose(set)) { keeper.close(set) },
                Push(title: L("Leave only it"), help: L("Opens the set and closes everything else")) { if keeper.others(than: set).isEmpty { keeper.leave(only: set) } else { alone = set } },
            ])
            .padding(.top, 13)
        }
        .padding(Metrics.cardMargin)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(SetSurface(look: set.look))
    }

    private func remove(_ set: AppSet) {
        settings.sets.removeAll { $0.id == set.id }
        settings.setKey(nil, for: set.id.uuidString)
    }
}

struct SetsBar: View {
    @ObservedObject var settings: Settings
    let keeper: Housekeeper
    @UIState private var new: AppSet?

    var body: some View {
        BottomBar(L("Sets: %ld", settings.sets.count), buttons: [Push(symbol: "plus", title: L("New set"), isMain: true) { new = AppSet(name: "", apps: keeper.chosen) }])
            .sheet(item: $new) { set in SetEditor(settings: settings, keeper: keeper, set: set, isNew: true) { new = nil } }
    }
}

/// Everything about a set: the name, the programs, the pages, the files, the look and the keys.
struct SetEditor: View {
    enum Tab: Hashable { case apps, pages, files, look, keys }

    @ObservedObject var settings: Settings
    let keeper: Housekeeper
    let isNew: Bool
    let close: () -> Void
    @UIState private var set: AppSet
    @UIState private var key: UInt32?
    @UIState private var chosen: Set<String>
    /// The programs that were marked because of a file: they go when it goes.
    @UIState private var brought: Set<String> = []
    @UIState private var tab: Tab
    @UIState private var address = ""
    @UIState private var browser: String?
    /// The name in the title stays while a new one is being written.
    private let before: String

    init(settings: Settings, keeper: Housekeeper, set: AppSet, isNew: Bool, tab: Tab = .apps, close: @escaping () -> Void) {
        self.settings = settings
        self.keeper = keeper
        self.isNew = isNew
        self.close = close
        before = set.name
        _set = UIState(initialValue: set)
        _key = UIState(initialValue: settings.keys[set.id.uuidString])
        _chosen = UIState(initialValue: Set(set.apps.map(\.id)))
        _tab = UIState(initialValue: tab)
    }

    var body: some View {
        Themed(settings: settings) {
            SheetFace(title: isNew ? L("New set") : L("Set “%@”", before), width: Metrics.editor) {
                HStack(spacing: 10) {
                    SetBadge(look: set.look, side: Metrics.input)
                    NameField(label: L("Name"), hint: L("For example, Work"), text: $set.name)
                }
                Segments(label: L("Set"), choices: [(Tab.apps, L("Apps")), (.pages, L("Pages")), (.files, L("Files")), (.look, L("Look")), (.keys, L("Keys"))], selection: $tab).padding(.top, 12)
                Group {
                    switch tab {
                    case .apps: ProgramPicker(apps: keeper.apps, chosen: $chosen)
                    case .pages: pages
                    case .files: files
                    case .look: SetLookEditor(look: $set.look)
                    case .keys: shortcut
                    }
                }
                .frame(height: Metrics.tabHeight, alignment: .top)
                .padding(.top, 12)
                SheetButtons(action: L("Save"), isReady: !NameField.clean(set.name).isEmpty && !(chosen.isEmpty && set.pages.isEmpty && set.files.isEmpty && PageRef.url(address) == nil), cancel: close, perform: save)
            }
            // The one of the window lies under the sheet.
            .overlay(alignment: .bottom) { if tab == .keys { NoticeView(notices: keeper.notices).padding(.bottom, Metrics.sheetMargin + Metrics.sheetButton.height + Metrics.noticeGap) } }
        }
    }

    private var pages: some View {
        VStack(alignment: .leading, spacing: 12) {
            PageField(address: $address, browser: $browser, add: addPage)
            if set.pages.isEmpty {
                EmptyNote(symbol: "globe", title: L("Pages"), text: L("They open and close together with the apps of the set."))
            } else {
                ScrollView(.vertical) {
                    Rows {
                        ForEach(set.pages) { page in
                            if page.id != set.pages.first?.id { Divide() }
                            SettingsRow(title: page.title, note: Browsers.all().first { $0.id == page.browser }?.name ?? L("Same as the system"), sign: { SignTile { Image(systemName: "globe").font(.system(size: 13, weight: .medium)) } }) {
                                RowSign(symbol: "trash", title: L("Delete")) { set.pages.removeAll { $0.id == page.id } }
                            }
                        }
                    }
                }
            }
        }
    }

    private var files: some View {
        VStack(alignment: .leading, spacing: 12) {
            Rows {
                SettingsRow(title: L("Add files"), note: L("Whatever a double click opens: a text, a project, a script. Its app gets a mark among the apps, so that it quits with the set.")) { RowEnd(L("Choose…"), action: addFiles) }
            }
            if set.files.isEmpty {
                EmptyNote(symbol: "doc", title: L("Files"), text: L("One click on the set, and you go on where you stopped."))
            } else {
                ScrollView(.vertical) {
                    Rows {
                        ForEach(set.files) { file in
                            if file.id != set.files.first?.id { Divide() }
                            SettingsRow(title: file.name, note: Self.note(file), sign: { ProgramIcon(image: file.icon, side: Metrics.icon).opacity(file.url == nil ? 0.5 : 1) }) {
                                RowSign(symbol: "trash", title: L("Delete")) { remove(file) }
                            }
                        }
                    }
                }
            }
        }
    }

    /// What opens the file and where it is, or what is wrong with it.
    private static func note(_ file: FileRef) -> String {
        guard let url = file.url else { return L("Not found: deleted, or on a disk that is not connected") }
        return (file.app?.name ?? L("No app for it on this Mac")) + ", " + Fmt.path(url.deletingLastPathComponent().path)
    }

    private var shortcut: some View {
        Rows(hasSigns: true) {
            SettingsRow(title: L("Keys"), note: L("They work even where you type")) {
                RowEnd(signs: [.reset(isReady: key != nil) { key = nil }]) {
                    KeyField(label: L("Keys"), start: settings.keyStart, key: key) { new in if new.map({ keeper.mayTake($0, for: set.id.uuidString) }) ?? true { key = new } }
                }
            }
            Divide()
            SettingsRow(title: L("What they do"), note: L("A click on the set in the menu bar does the same")) {
                RowEnd { PopUp(label: L("What they do"), choices: AppSet.Deed.allCases.map { ($0, $0.title) }, selection: $set.deed) }
            }
        }
    }

    private func addPage() {
        guard PageRef.url(address) != nil else { return }
        set.pages.append(PageRef(address: address.trimmingCharacters(in: .whitespacesAndNewlines), browser: browser))
        address = ""
    }

    private func addFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.prompt = L("Add")
        guard panel.runModal() == .OK else { return }
        for url in panel.urls where !set.files.contains(where: { $0.path == url.path }) {
            // A program is one of the programs.
            if url.pathExtension == "app" {
                if let id = Bundle(url: url)?.bundleIdentifier { mark(AppRef(id: id, name: AppTraits.shown(url))) }
                continue
            }
            let file = FileRef(url)
            set.files.append(file)
            if let app = file.app, mark(app.ref) { brought.insert(app.id) }
        }
    }

    /// False: it has its mark already, or it never quits.
    @discardableResult
    private func mark(_ app: AppRef) -> Bool {
        guard ![AppsKeeper.own, AppsKeeper.finder].contains(app.id), chosen.insert(app.id).inserted else { return false }
        if !set.apps.contains(where: { $0.id == app.id }) { set.apps.append(app) }
        return true
    }

    private func remove(_ file: FileRef) {
        set.files.removeAll { $0.id == file.id }
        if let app = file.app, !set.files.contains(where: { $0.app == app }), brought.remove(app.id) != nil { chosen.remove(app.id) }
    }

    private func save() {
        // An address that has been written but not added yet is meant all the same.
        addPage()
        var set = set
        set.name = NameField.clean(set.name)
        let known = ProgramPicker.refs(chosen, keeper.apps)
        // A program that is not on this Mac just now stays in its set.
        set.apps = known + set.apps.filter { app in chosen.contains(app.id) && !known.contains { $0.id == app.id } }
        if let index = settings.sets.firstIndex(where: { $0.id == set.id }) { settings.sets[index] = set } else { settings.sets.append(set) }
        settings.setKey(key, for: set.id.uuidString)
        keeper.choice.tab = .sets
        close()
    }
}

extension AppSet.Deed {
    var title: String {
        switch self {
        case .toggle: return L("Open or quit")
        case .open: return L("Open")
        case .close: return L("Quit")
        case .alone: return L("Leave only it")
        }
    }
}

/// The sign, the color, the frame and the background of a set.
private struct SetLookEditor: View {
    @Binding var look: SetLook
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 12), spacing: 5) {
                ForEach(SetLook.symbols, id: \.self) { symbol in
                    let isChosen = look.symbol == symbol, shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
                    Button { look.symbol = symbol } label: {
                        Image(systemName: symbol)
                            .font(.system(size: 14.5, weight: .medium))
                            .foregroundStyle(isChosen ? look.tint.ink(palette) : palette.text.color)
                            .frame(maxWidth: .infinity, minHeight: Metrics.symbol)
                            .background { if isChosen { shape.fill(look.tint.fill(palette)) } else { shape.fill(palette.button.color) } }
                            .contentShape(shape)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: symbol))
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
                }
            }
            HStack(spacing: 0) {
                ForEach(Array(SetTint.allCases.enumerated()), id: \.element) { number, tint in
                    if number > 0 { Spacer(minLength: 0) }
                    Button { look.tint = tint } label: {
                        Circle().fill(tint.fill(palette)).frame(width: Metrics.tint, height: Metrics.tint)
                            .overlay { if look.tint == tint { Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(tint.ink(palette)) } }
                            .frame(width: Metrics.tintPlace, height: Metrics.tintPlace)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: L("Color") + " \(number + 1)"))
                    .accessibilityAddTraits(look.tint == tint ? .isSelected : [])
                }
            }
            Rows {
                ToggleRow(L("Colored frame"), isOn: $look.hasFrame)
                Divide()
                ToggleRow(L("Colored background"), isOn: $look.hasFill)
            }
        }
    }
}
