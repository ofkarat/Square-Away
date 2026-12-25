// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import SwiftUI

/// One key puts away the game or the film and shows the work, another one makes two programs change places.
struct SwapPage: View {
    @ObservedObject var settings: Settings
    let keeper: Housekeeper
    @ObservedObject var choice: AppChoice

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Segments(label: L("Quick switch"), choices: [(AppChoice.Swap.one, L("Put away and bring back")), (.pairs, L("Two apps"))], selection: $choice.swap)
            switch choice.swap {
            case .one: SwapTab(settings: settings, keeper: keeper)
            case .pairs: PairsTab(settings: settings, keeper: keeper, apps: keeper.apps)
            }
        }
        .onAppear { keeper.apps.lookAtInstalled() }
    }
}

/// Everything goes away with one key and comes back with the same.
private struct SwapTab: View {
    @ObservedObject var settings: Settings
    let keeper: Housekeeper
    @UIState private var picks: Picks?
    @Environment(\.palette) private var palette

    /// Which list of programs is being chosen.
    private enum Picks: String, Identifiable { case away, shown; var id: String { rawValue } }
    private enum Shown: Hashable { case nothing, chosen, set(UUID) }

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.part) {
            Card(padding: 18) {
                VStack(spacing: 14) {
                    SwapPicture(settings: settings, keeper: keeper)
                    Text(verbatim: L("The break is over, or somebody is coming? One key puts away the game or the film, silences the Mac and shows your work.") + " " + L("The same key brings everything back."))
                        .font(.system(size: 13))
                        .foregroundStyle(palette.secondary.color)
                        .multilineTextAlignment(.center)
                        .lineSpacing(2)
                        .frame(maxWidth: Metrics.words)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity)
            }
            Rows(hasSigns: true) {
                ToggleRow(L("Keyboard shortcuts"), L("They work in every app"), isOn: $settings.usesHotKeys)
                Divide()
                KeyRow(title: L("Keys"), note: L("They work even where you type"), name: HotKeys.Command.swap.rawValue, settings: settings, keeper: keeper).disabled(!settings.usesHotKeys)
            }
            Part(title: L("What goes away")) {
                Rows {
                    Segments(label: L("What goes away"), choices: [(QuickSwitch.Away.front, L("The app in front")), (.chosen, L("Only chosen")), (.all, L("Everything"))], selection: $settings.swap.away).padding(.vertical, 12)
                    Divide()
                    list(settings.swap.apps, .away).disabled(settings.swap.away != .chosen)
                    Divide()
                    SettingsRow(title: L("How")) {
                        Segments(label: L("How"), choices: [(false, L("Hide in the Dock")), (true, L("Quit"))], selection: $settings.swap.closes).frame(width: Metrics.wideSegments)
                    }
                    Divide()
                    ToggleRow(L("Silence the Mac"), L("The sound comes back together with everything else"), isOn: $settings.swap.mutes)
                }
            }
            Part(title: L("What comes instead")) {
                Rows {
                    SettingsRow(title: L("Show")) { RowEnd { PopUp(label: L("What comes instead"), choices: choices, selection: shown) } }
                    Divide()
                    list(settings.swap.shown, .shown).disabled(shown.wrappedValue != .chosen)
                }
            }
        }
        .sheet(item: $picks) { picks in
            AppsSheet(settings: settings, apps: keeper.apps, title: picks == .away ? L("What goes away") : L("What comes instead"), chosen: picks == .away ? settings.swap.apps : settings.swap.shown) { new in
                if let new { if picks == .away { settings.swap.apps = new } else { settings.swap.shown = new } }
                self.picks = nil
            }
        }
    }

    private func list(_ apps: [AppRef], _ kind: Picks) -> some View { ChosenRow(apps: apps, keeper: keeper.apps) { picks = kind } }

    private var choices: [(value: Shown, title: String)] {
        [(.nothing, L("What was behind"))] + settings.sets.map { (.set($0.id), L("Set “%@”", $0.name)) } + [(.chosen, L("Chosen apps"))]
    }

    private var shown: Binding<Shown> {
        Binding(get: {
            if let set = settings.swap.set, settings.sets.contains(where: { $0.id == set }) { return .set(set) }
            return settings.swap.shown.isEmpty ? .nothing : .chosen
        }, set: { new in
            settings.swap.set = nil
            switch new {
            case .nothing: settings.swap.shown = []
            case .chosen: if settings.swap.shown.isEmpty { picks = .shown }
            case .set(let id): settings.swap.set = id
            }
        })
    }
}

/// The programs chosen for something, and the button to choose others.
private struct ChosenRow: View {
    let apps: [AppRef]
    let keeper: AppsKeeper
    let choose: () -> Void
    @Environment(\.palette) private var palette
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        HStack(spacing: Metrics.rowGap) {
            Group {
                if apps.isEmpty { Text(verbatim: L("Nothing is chosen yet")).font(.system(size: 13)).foregroundStyle(palette.secondary.color) } else { IconRow(apps: apps, keeper: keeper, side: Metrics.icon, most: 5) }
            }
            .opacity(isEnabled ? 1 : 0.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            RowEnd(L("Choose…"), action: choose)
        }
        .frame(minHeight: Metrics.row)
    }
}

/// What will happen, in signs: the keys, what goes away, the sound, what comes.
private struct SwapPicture: View {
    @ObservedObject var settings: Settings
    let keeper: Housekeeper
    @Environment(\.palette) private var palette

    var body: some View {
        let plan = settings.swap, set = settings.sets.first { $0.id == plan.set }
        HStack(spacing: 14) {
            Text(verbatim: settings.combo(HotKeys.Command.swap.rawValue)?.text ?? "?")
                .font(.system(size: 17, weight: .semibold))
                .padding(.horizontal, 14)
                .frame(minWidth: Metrics.swapKeys.width, minHeight: Metrics.swapKeys.height)
                .background(palette.button.color, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(palette.line.color, lineWidth: 1))
            arrow
            stage(isAway: true) {
                switch plan.away {
                case .front: sign("macwindow")
                case .all: sign("macwindow.on.rectangle")
                case .chosen: if plan.apps.isEmpty { sign("macwindow") } else { icons(plan.apps) }
                }
            }
            sign("speaker.slash.fill", 17).opacity(plan.mutes ? 1 : 0.25)
            arrow
            stage(isAway: false) {
                if let set { SetBadge(look: set.look, side: Metrics.bareBadge) } else if plan.shown.isEmpty { sign("macwindow") } else { icons(plan.shown) }
            }
        }
        .accessibilityHidden(true)
    }

    private var arrow: some View { Image(systemName: Loc.isRightToLeft ? "arrow.left" : "arrow.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(palette.secondary.color) }
    private func sign(_ name: String, _ size: CGFloat = 21) -> some View { Image(systemName: name).font(.system(size: size, weight: .medium)).foregroundStyle(palette.accent.color) }

    private func icons(_ apps: [AppRef]) -> some View {
        HStack(spacing: 3) { ForEach(apps.prefix(3)) { ProgramIcon(image: keeper.apps.icon($0.id), side: apps.count > 1 ? 25 : 32) } }
    }

    private func stage<Content: View>(isAway: Bool, @ViewBuilder _ content: () -> Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        return content()
            .opacity(isAway ? 0.5 : 1)
            .frame(minWidth: Metrics.swapStage.width, minHeight: Metrics.swapStage.height)
            .padding(.horizontal, 6)
            .background((isAway ? palette.field : palette.chosen).color, in: shape)
            .overlay { if isAway { shape.strokeBorder(palette.secondary.color.opacity(0.55), style: StrokeStyle(lineWidth: 1.4, dash: [4, 4])) } else { shape.strokeBorder(palette.line.color, lineWidth: 1) } }
    }
}

/// Programs to choose, on a sheet of their own.
private struct AppsSheet: View {
    @ObservedObject var settings: Settings
    let apps: AppsKeeper
    let title: String
    let done: ([AppRef]?) -> Void
    private let before: [AppRef]
    @UIState private var chosen: Set<String>

    init(settings: Settings, apps: AppsKeeper, title: String, chosen: [AppRef], done: @escaping ([AppRef]?) -> Void) {
        (self.settings, self.apps, self.title, self.done, before) = (settings, apps, title, done, chosen)
        _chosen = UIState(initialValue: Set(chosen.map(\.id)))
    }

    var body: some View {
        Themed(settings: settings) {
            SheetFace(title: title, width: Metrics.editor) {
                ProgramPicker(apps: apps, chosen: $chosen).frame(height: Metrics.texts)
                SheetButtons(action: L("Save"), cancel: { done(nil) }) {
                    // Those chosen before keep their order: the first one is in front.
                    let refs = ProgramPicker.refs(chosen, apps), kept = before.filter { chosen.contains($0.id) }
                    done(kept + refs.filter { app in !kept.contains { $0.id == app.id } })
                }
            }
        }
    }
}

// MARK: - Two programs

private struct PairsTab: View {
    @ObservedObject var settings: Settings
    let keeper: Housekeeper
    @ObservedObject var apps: AppsKeeper
    @Environment(\.palette) private var palette

    var body: some View {
        let words = L("One key hides the first app and shows the second, even if it is minimized or closed. Press again, and they change places.")
        if settings.pairs.isEmpty {
            Card { EmptyNote(symbol: "arrow.left.arrow.right", title: L("Two apps"), text: words) }
        } else {
            Text(verbatim: words).font(.system(size: 13)).foregroundStyle(palette.secondary.color).lineSpacing(3).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4)
            ForEach($settings.pairs) { $pair in card($pair) }
        }
    }

    private func card(_ pair: Binding<AppPair>) -> some View {
        let value = pair.wrappedValue
        return Rows(hasSigns: true) {
            VStack(spacing: 7) {
                HStack(spacing: 22) {
                    picture(value.first)
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(palette.onText.color)
                        .frame(width: Metrics.pairSign, height: Metrics.pairSign)
                        .background(palette.onFill, in: Circle())
                        .opacity(value.isWhole ? 1 : 0.45)
                    picture(value.second)
                }
                .accessibilityHidden(true)
                HStack(spacing: Metrics.gap) {
                    name(value.first)
                    name(value.second)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)
            Divide()
            SettingsRow(title: L("First app")) { RowEnd { list(L("First app"), pair.first, other: value.second) } }
            Divide()
            SettingsRow(title: L("Second app")) { RowEnd { list(L("Second app"), pair.second, other: value.first) } }
            Divide()
            KeyRow(title: L("Keys"), note: L("They work even where you type"), name: value.id.uuidString, settings: settings, keeper: keeper).disabled(!settings.usesHotKeys)
            ButtonRow(buttons: [
                Push(title: L("Delete the pair")) {
                    settings.setKey(nil, for: value.id.uuidString)
                    settings.pairs.removeAll { $0.id == value.id }
                },
                Push(title: L("Try it now"), isReady: value.isWhole) { keeper.press(value) },
            ])
            .padding(.top, 3)
            .padding(.bottom, Metrics.rowMargin)
        }
    }

    @ViewBuilder private func picture(_ app: AppRef?) -> some View {
        if let app {
            ProgramPicture(image: apps.icon(app.id), side: Metrics.pairIcon)
        } else {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(palette.secondary.color.opacity(0.6), style: StrokeStyle(lineWidth: 1.4, dash: [5, 4]))
                .frame(width: Metrics.pairIcon, height: Metrics.pairIcon)
        }
    }

    private func name(_ app: AppRef?) -> some View {
        Text(verbatim: app?.name ?? L("Choose an app")).font(.system(size: 12.5, weight: .semibold)).foregroundStyle((app == nil ? palette.secondary : palette.text).color).lineLimit(1).frame(width: Metrics.pairName)
    }

    /// All programs of the Mac but the other one of the pair. One that is not here just now stays in its place.
    private func list(_ label: String, _ app: Binding<AppRef?>, other: AppRef?) -> some View {
        var all = apps.installed.map(\.ref)
        if let now = app.wrappedValue, !all.contains(where: { $0.id == now.id }) { all.append(now) }
        let choices = (app.wrappedValue == nil ? [("", L("Choose an app"))] : []) + all.filter { $0.id != other?.id }.map { ($0.id, $0.name) }
        return PopUp(label: label, choices: choices, selection: Binding(get: { app.wrappedValue?.id ?? "" }, set: { id in app.wrappedValue = all.first { $0.id == id } }), picture: { $0.isEmpty ? nil : apps.smallIcon($0) })
    }
}

struct SwapBar: View {
    @ObservedObject var settings: Settings
    let keeper: Housekeeper
    @ObservedObject var switcher: Switcher
    @ObservedObject var choice: AppChoice

    var body: some View {
        switch choice.swap {
        case .one:
            BottomBar(settings.combo(HotKeys.Command.swap.rawValue)?.text ?? L("No key"), settings.usesHotKeys ? L("puts away and brings back") : L("Keyboard shortcuts are off"), buttons: [
                Push(symbol: "arrow.uturn.backward", title: L("Bring everything back"), isReady: switcher.isAway) { switcher.back() },
                Push(symbol: "arrow.left.arrow.right", title: L("Try it now"), isMain: true) { keeper.swap() },
            ])
        case .pairs:
            BottomBar(L("Pairs: %ld", settings.pairs.count), settings.usesHotKeys ? L("Each pair has a key of its own") : L("Keyboard shortcuts are off"), buttons: [
                Push(symbol: "plus", title: L("New pair"), isMain: true) { keeper.addPair() },
            ])
        }
    }
}
