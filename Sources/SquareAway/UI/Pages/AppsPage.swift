// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import SwiftUI

/// The programs: what is open now, the sets, and the rules for what happens by itself.
struct AppsPage: View {
    @ObservedObject var settings: Settings
    let keeper: Housekeeper
    @ObservedObject var choice: AppChoice

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Segments(label: L("Apps"), choices: [(AppChoice.Tab.open, L("Open now")), (.sets, L("Sets")), (.plan, L("Rules"))], selection: $choice.tab)
            switch choice.tab {
            case .open: OpenTab(keeper: keeper, apps: keeper.apps, choice: choice, settings: settings)
            case .sets: SetsTab(settings: settings, keeper: keeper, apps: keeper.apps)
            case .plan: PlanTab(settings: settings, keeper: keeper, planner: keeper.planner)
            }
        }
        .onAppear { keeper.apps.lookAtInstalled() }
    }
}

/// The bar under the programs says exactly what every button will do.
struct AppsBar: View {
    @ObservedObject var settings: Settings
    let keeper: Housekeeper
    @ObservedObject var choice: AppChoice

    var body: some View {
        switch choice.tab {
        case .open: OpenBar(settings: settings, keeper: keeper, apps: keeper.apps, choice: choice, switcher: keeper.switcher)
        case .sets: SetsBar(settings: settings, keeper: keeper)
        case .plan: PlanBar(settings: settings, keeper: keeper, planner: keeper.planner)
        }
    }
}

extension AppAction {
    var title: String {
        switch self {
        case .open: return L("Open")
        case .hide: return L("Hide")
        case .close: return L("Quit")
        case .hideOthers: return L("Hide Others")
        case .closeOthers: return L("Quit the others")
        case .arrange: return L("Arrange windows")
        }
    }

    var symbol: String {
        switch self {
        case .open: return "arrow.up.forward"
        case .hide, .hideOthers: return "eye.slash"
        case .close: return "xmark"
        case .closeOthers: return "xmark.square"
        case .arrange: return "rectangle.3.group"
        }
    }
}

// MARK: - Open now

private struct OpenTab: View {
    let keeper: Housekeeper
    @ObservedObject var apps: AppsKeeper
    @ObservedObject var choice: AppChoice
    @ObservedObject var settings: Settings
    @UIState private var new: AppSet?
    /// The programs that are about to close, while the question is open.
    @UIState private var closing: [AppRef]?
    @Environment(\.palette) private var palette

    private var shown: [InstalledApp] { apps.installed.filter { apps.open.contains($0.id) } }

    var body: some View {
        let chosen = keeper.chosen, open = apps.open.count
        let all = L("Open now: %ld. Nothing is chosen, so the buttons below are for all of them", open), some = L("Chosen: %1$ld of %2$ld. The buttons below are for these only", chosen.count, open)
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 10) {
                Steady(chosen.isEmpty ? all : some, others: [all, some])
                    .font(.system(size: 13))
                    .foregroundStyle(palette.secondary.color)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
                ButtonRow(buttons: [
                    Push(title: L("Choose all"), isReady: chosen.count < open) { choice.apps = apps.open },
                    Push(title: L("Choose none"), isReady: !chosen.isEmpty) { choice.apps = [] },
                    Push(title: L("Quit the others"), isReady: !chosen.isEmpty && chosen.count < open) { closing = apps.targets(.closeOthers, chosen) },
                    Push(title: L("Into a new set"), isReady: !chosen.isEmpty) { new = AppSet(name: "", apps: chosen) },
                ])
            }
            Card(padding: 8) {
                if shown.isEmpty {
                    EmptyNote(symbol: "moon.zzz", title: L("No apps are open. Silence"))
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: Metrics.program, maximum: Metrics.program), spacing: Metrics.programGap)], alignment: .leading, spacing: Metrics.programGap) { ForEach(shown) { tile($0) } }
                }
            }
        }
        .sheet(item: $new) { set in SetEditor(settings: settings, keeper: keeper, set: set, isNew: true) { new = nil } }
        .modifier(ClosingQuestion(settings: settings, keeper: keeper, closing: $closing))
    }

    private func tile(_ app: InstalledApp) -> some View {
        AppTile(name: app.name, image: apps.icon(app.id), isChosen: choice.apps.contains(app.id), isHidden: apps.hidden.contains(app.id)) {
            if choice.apps.contains(app.id) { choice.apps.remove(app.id) } else { choice.apps.insert(app.id) }
        }
        .contextMenu {
            Button { Task { await apps.bringForward(app.id) } } label: { Text(verbatim: L("Show")) }
            Button { keeper.perform(.hide, [app.ref]) } label: { Text(verbatim: L("Hide")) }
            Button { keeper.perform(.close, [app.ref]) } label: { Text(verbatim: L("Quit")) }
            if Remover.isRemovable(app) {
                Divider()
                Button { keeper.show(.removal); keeper.remover.look(for: app, among: apps.installed) } label: { Text(verbatim: L("Uninstall…")) }
            }
        }
    }
}

/// Asks before several programs are closed at once.
private struct ClosingQuestion: ViewModifier {
    let settings: Settings
    let keeper: Housekeeper
    @Binding var closing: [AppRef]?

    func body(content: Content) -> some View {
        content.sheet(isPresented: Binding(get: { closing != nil }, set: { if !$0 { closing = nil } })) {
            let list = closing ?? []
            Themed(settings: settings) {
                QuestionSheet(title: L("Quit all these apps?"), text: L("Those with unsaved documents will ask first: %@", Fmt.list(list.map(\.name))), action: L("Quit"), close: { closing = nil }) { keeper.perform(.close, list) }
            }
        }
    }
}

/// The three buttons are for the chosen programs, and without a choice for all of them.
private struct OpenBar: View {
    @ObservedObject var settings: Settings
    let keeper: Housekeeper
    @ObservedObject var apps: AppsKeeper
    @ObservedObject var choice: AppChoice
    @ObservedObject var switcher: Switcher
    @UIState private var closing: [AppRef]?

    var body: some View {
        let chosen = keeper.chosen, ids = Set(chosen.map(\.id)), isAll = chosen.isEmpty
        let canHide = isAll ? !apps.open.subtracting(apps.hidden).subtracting(settings.untouched).isEmpty : !ids.isSubset(of: apps.hidden)
        let canShow = isAll ? apps.canBringBack || switcher.isAway : !ids.isDisjoint(with: apps.hidden)
        BottomBar(buttons: [
            Push(symbol: "eye.slash", title: L("Hide"), isReady: canHide) { if isAll { keeper.hideAll() } else { keeper.perform(.hide, chosen) } },
            Push(symbol: "eye", title: L("Show"), isReady: canShow) { if isAll { keeper.bringBack() } else { Task { await apps.bringBack(only: ids) } } },
            Push(symbol: "xmark", title: L("Quit"), isMain: true, isReady: !apps.open.isEmpty) { if isAll { closing = apps.targets(.closeOthers, []) } else { keeper.perform(.close, chosen) } },
        ])
        .modifier(ClosingQuestion(settings: settings, keeper: keeper, closing: $closing))
    }
}
