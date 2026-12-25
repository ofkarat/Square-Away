// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import SwiftUI

/// The rules: what is done with programs by itself, at a time or when something happens.
struct PlanTab: View {
    @ObservedObject var settings: Settings
    let keeper: Housekeeper
    @ObservedObject var planner: Planner
    @UIState private var edited: PlannedTask?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if planner.tasks.isEmpty {
                Card {
                    EmptyNote(symbol: "clock.arrow.2.circlepath", title: L("Rules"), text: L("Apps, pages and windows can take care of themselves: at a set time, when another app opens or quits, when you connect a display. A minute before quitting anything by the clock I will ask whether it still suits you."))
                }
            } else {
                Rows {
                    ForEach(planner.tasks) { task in
                        if task.id != planner.tasks.first?.id { Divide() }
                        row(task)
                    }
                }
            }
        }
        .sheet(item: $edited) { task in Themed(settings: settings) { RuleEditor(settings: settings, keeper: keeper, task: task) { edited = nil } } }
    }

    private func row(_ task: PlannedTask) -> some View {
        SettingsRow(title: Self.title(task, keeper), note: Self.note(task), sign: { SignTile { Image(systemName: task.action.symbol).font(.system(size: 13, weight: .medium)) } }) {
            HStack(spacing: Metrics.signGap) {
                RowSign(symbol: "pencil", title: L("Change")) { edited = task }
                RowSign(symbol: "trash", title: L("Delete")) { planner.remove(task.id) }
                RowToggle(title: Self.title(task, keeper), isOn: Binding(get: { task.isOn }, set: { planner.set(task.id, isOn: $0) })).padding(.leading, Metrics.signGap)
            }
        }
    }

    /// "Quit: Mail, Notes and 3 more", "Quit all apps", "Quit all except: Music".
    static func title(_ task: PlannedTask, _ keeper: Housekeeper) -> String {
        if task.action == .arrange { return L("Arrange windows") }
        if let set = keeper.set(of: task) { return task.action.title + ": " + set.name }
        if let pages = task.pages, !pages.isEmpty { return (task.action.isClosing ? L("Close") : task.action.title) + ": " + Fmt.list(pages.map(\.title)) }
        if task.action.isAboutOthers, task.apps.isEmpty { return task.action.isClosing ? L("Quit all apps") : L("Hide all") }
        // A new rule that does not know its programs yet.
        if task.apps.isEmpty { return task.action.title + "…" }
        let names = task.apps.prefix(3).map(\.name), rest = task.apps.count - names.count
        let list = Fmt.list(names) + (rest > 0 ? " " + L("and %ld more", rest) : "")
        if task.action.isAboutOthers { return task.action.isClosing ? L("Quit all except: %@", list) : L("Hide all except: %@", list) }
        return task.action.title + ": " + list
    }

    static func note(_ task: PlannedTask) -> String {
        if let event = task.event { return event.title }
        return task.repetition == .never ? Fmt.moment(task.date) : task.repetition.title + ", " + Fmt.time(task.date)
    }
}

extension RuleEvent {
    var title: String {
        guard let app else { return kind.title }
        return kind == .opened ? L("When %@ opens", app.name) : L("When %@ quits", app.name)
    }
}

extension RuleEvent.Kind {
    var title: String {
        switch self {
        case .opened: return L("When an app opens")
        case .quit: return L("When an app quits")
        case .displayAdded: return L("When a display is connected")
        case .displayRemoved: return L("When a display is disconnected")
        case .pluggedIn: return L("When the Mac is plugged in")
        case .onBattery: return L("When the Mac goes on battery")
        case .woke: return L("When the Mac wakes up")
        case .login: return L("After login")
        }
    }
}

extension PlannedTask.Repetition {
    var title: String {
        switch self {
        case .never: return L("Once")
        case .daily: return L("Every day")
        case .workdays: return L("On workdays")
        case .weekend: return L("At weekends")
        }
    }
}

struct PlanBar: View {
    @ObservedObject var settings: Settings
    let keeper: Housekeeper
    @ObservedObject var planner: Planner
    @UIState private var isAdding = false

    var body: some View {
        BottomBar(L("Rules: %ld", planner.tasks.count), planner.next.map { L("Next: %@", Fmt.moment($0.date, isInside: true)) }, buttons: [Push(symbol: "plus", title: L("New rule"), isMain: true) { isAdding = true }])
            .sheet(isPresented: $isAdding) { Themed(settings: settings) { RuleEditor(settings: settings, keeper: keeper, task: nil) { isAdding = false } } }
    }
}
