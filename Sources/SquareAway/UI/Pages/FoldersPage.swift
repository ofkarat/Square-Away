// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit
import SwiftUI

/// One view for all folders in Finder at once.
struct FoldersPage: View {
    @ObservedObject var settings: Settings
    @ObservedObject var folders: FolderKeeper

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.part) {
            Rows {
                SettingsRow(title: L("Group by"), sign: { sign("square.stack.3d.up") }) { RowEnd { groups($settings.folderView.group) } }
                Divide()
                SettingsRow(title: L("Sort by"), note: L("Inside the groups"), sign: { sign("arrow.up.arrow.down") }) { RowEnd { sorts($settings.folderView.sort) } }
            }
            Part(title: L("Where")) {
                Rows {
                    row("house", L("My folders"), L("The desktop, documents, downloads and every folder inside them"), $settings.places.home)
                    Divide()
                    row("icloud", "iCloud Drive", nil, $settings.places.iCloud)
                    Divide()
                    row("square.grid.2x2", L("Applications"), nil, $settings.places.applications)
                    Divide()
                    row("externaldrive", L("Connected disks"), nil, $settings.places.disks)
                    Divide()
                    row("books.vertical", L("Hidden Library"), L("Thousands of folders with the settings of your apps. You will hardly ever look in there."), $settings.places.library)
                    Divide()
                    row("chevron.left.forwardslash.chevron.right", L("Development folders"), L("Git projects, down to the deepest folder. Git does not notice the files of Finder: I add them to its list once. Switched off, whole projects stay without groups, and I take the files of Finder out."), $settings.places.projects)
                }
            }
            rules
        }
        .disabled(folders.isBusy)
    }

    private func sign(_ name: String) -> some View { SignTile { Image(systemName: name).font(.system(size: 13, weight: .medium)) } }

    private func groups(_ value: Binding<FolderGroup>, _ symbol: String? = nil) -> some View {
        PopUp(label: L("Group by"), choices: FolderGroup.allCases.map { ($0, $0.title) }, selection: value, symbol: symbol)
    }

    private func sorts(_ value: Binding<FolderSort>, _ symbol: String? = nil) -> some View {
        PopUp(label: L("Sort by"), choices: FolderSort.allCases.map { ($0, $0.title) }, selection: value, symbol: symbol)
    }

    private func row(_ symbol: String, _ title: String, _ note: String?, _ value: Binding<Bool>) -> some View {
        ToggleRow(title: title, note: note, isOn: value) { sign(symbol) }
    }

    // MARK: Folders with a view of their own

    private var rules: some View {
        Part(title: L("Folders with a view of their own")) {
            Rows(hasSigns: !settings.rules.isEmpty) {
                ForEach(settings.rules) { rule in
                    row(rule)
                    Divide()
                }
                SettingsRow(title: L("Add a folder or a disk"), note: L("For example, downloads by date")) { RowEnd(L("Choose…"), action: choose) }
            }
        }
    }

    /// The signs of the first card say which list is which.
    private func row(_ rule: FolderRule) -> some View {
        func part<Value>(_ part: WritableKeyPath<FolderView, Value>) -> Binding<Value> {
            Binding(get: { rule.view[keyPath: part] }, set: { new in
                if let index = settings.rules.firstIndex(where: { $0.id == rule.id }) { settings.rules[index].view[keyPath: part] = new }
            })
        }
        return VStack(alignment: .trailing, spacing: 0) {
            SettingsRow(title: FileManager.default.displayName(atPath: rule.path), note: Fmt.path(rule.path)) {
                RowEnd(signs: [RowSign(symbol: "trash", title: L("Delete")) { settings.rules.removeAll { $0.id == rule.id } }]) { groups(part(\.group), "square.stack.3d.up") }
            }
            RowEnd { sorts(part(\.sort), "arrow.up.arrow.down") }.padding(.bottom, 9)
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = L("Add")
        guard panel.runModal() == .OK else { return }
        for path in panel.urls.map(\.path) where !settings.rules.contains(where: { $0.path == path }) {
            settings.rules.append(FolderRule(path: path, view: FolderView(group: .none, sort: .name)))
        }
    }
}

/// The bar under the settings: how things are, the way back and the button.
struct FoldersBar: View {
    @ObservedObject var settings: Settings
    @ObservedObject var folders: FolderKeeper
    @UIState private var asks = false

    var body: some View {
        BottomBar(buttons: [
            Push(symbol: "arrow.uturn.backward", title: L("Put back as it was"), isReady: folders.canRestore && !folders.isBusy) { folders.restore() },
            // While the folders are only being looked at, nothing is lost by stopping.
            isLooking ? Push(symbol: "stop.fill", title: L("Stop")) { folders.cancel() }
                : Push(symbol: "folder", title: L("Tidy up"), isMain: true, isReady: !folders.isBusy && !(settings.places.isEmpty && settings.rules.isEmpty)) { asks = true },
        ]) { state }
            .onDisappear { folders.forgetOutcome() }
            .sheet(isPresented: $asks) {
                Themed(settings: settings) {
                    QuestionSheet(title: L("Tidy all folders"),
                                  text: L("Finder will close for a few seconds and open again. Files stay where they are: only the view changes, and you can put it back."),
                                  action: L("Tidy up"), close: { asks = false }) {
                        folders.tidy(settings.folderView, places: settings.places, rules: settings.rules)
                    }
                }
            }
    }

    private var isLooking: Bool { if case .looking = folders.phase { return true } else { return false } }

    @ViewBuilder private var state: some View {
        switch folders.phase {
        case .idle:
            if case .done(let report) = folders.outcome {
                BarState(title: L("Folders: %ld", report.folders), note: L("tidied in %@", Fmt.exact(max(1, report.seconds))))
            } else if let last = folders.last {
                BarState(title: L("Last time"), note: Fmt.day(last, short: true) + ", " + Fmt.time(last))
            } else {
                BarState(title: L("I have not been here yet"))
            }
        case .looking(let count): BarState(title: L("Looking: %ld", count))
        case .writing(let share): Progress(title: L("Putting in order"), share: share)
        case .restoring(let share): Progress(title: L("Putting back"), share: share)
        }
    }

    private struct Progress: View {
        let title: String
        let share: Double
        @Environment(\.palette) private var palette

        var body: some View {
            VStack(alignment: .leading, spacing: 7) {
                BarState(title: title)
                GeometryReader { area in
                    ZStack(alignment: .leading) {
                        Capsule().fill(palette.switchOff.color)
                        Capsule().fill(palette.onFill).frame(width: max(Metrics.progress, area.size.width * share))
                    }
                }
                .frame(height: Metrics.progress)
                .padding(.trailing, 12)
            }
            .accessibilityElement(children: .combine)
            .accessibilityValue(Text(verbatim: Fmt.percent(Int(share * 100))))
        }
    }

    static func text(_ outcome: FolderKeeper.Outcome) -> String {
        switch outcome {
        case .done(let report):
            var text = report.changed == 0 ? L("Folders looked through: %ld. Everything was in order already. Suspicious", report.folders)
                : L("Folders looked through: %1$ld, put in order: %2$ld, in %3$@", report.folders, report.changed, Fmt.exact(max(1, report.seconds)))
            if report.strays > 0 { text += ". " + L("Taken out of Git projects: %ld", report.strays) }
            if report.spared > 0, !report.sparesProjects { text += ". " + L("Git projects left as they are: %ld", report.spared) }
            return report.sparesProjects ? text + ". " + L("I could not add the line to the list of Git, so I left the projects alone") : text
        case .stopped: return L("Stopped. Nothing has changed")
        case .restored(let count): return L("Put back: %ld. As if I had never been here", count)
        case .finderStays: return L("Finder would not close, so I changed nothing. Try again in a minute")
        case .failed(let reason): return reason
        }
    }
}

extension FolderGroup {
    var title: String {
        switch self {
        case .none: return L("No groups")
        case .kind: return L("Kind")
        case .name: return L("Name")
        case .application: return L("Application")
        case .lastOpened: return L("Date last opened")
        case .added: return L("Date added")
        case .modified: return L("Date modified")
        case .created: return L("Date created")
        case .size: return L("Size")
        case .tags: return L("Tags")
        }
    }
}

extension FolderSort {
    var title: String {
        switch self {
        case .name: return L("Name")
        case .kind: return L("Kind")
        case .lastOpened: return L("Date last opened")
        case .added: return L("Date added")
        case .modified: return L("Date modified")
        case .created: return L("Date created")
        case .size: return L("Size")
        case .tags: return L("Tags")
        }
    }
}
