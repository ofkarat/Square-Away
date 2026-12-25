// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import SwiftUI

/// How the windows are to stand: all of them, some of them, and the layouts to come back to.
struct WindowsPage: View {
    @ObservedObject var settings: Settings
    let keeper: Housekeeper
    @ObservedObject var windows: WindowKeeper
    @UIState private var group: [WindowLayout] = WindowLayout.same
    @UIState private var renaming: SavedLayout?
    @UIState private var addsApps = false
    @UIState private var showsFullAccess = false
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.part) {
            if windows.access == .none { AccessCard(windows: windows) { showsFullAccess = true } }
            arranging
            fullScreen
            places
            layouts
            fullAccess
        }
        .onAppear { group = WindowLayout.shared.contains(settings.layout) ? WindowLayout.shared : WindowLayout.same }
        .task {
            if !DryRun.isOn { await windows.checkAccess() }
            // Windows come and go. While other windows cover this one, nobody is looking.
            while !Task.isCancelled {
                if !windows.isBusy, NSApp.occlusionState.contains(.visible) { await windows.look() }
                try? await Task.sleep(nanoseconds: 1_500_000_000)
            }
        }
        .sheet(item: $renaming) { layout in
            Themed(settings: settings) {
                NameSheet(title: layout.name, name: layout.name) { name in
                    if let name, let index = settings.layouts.firstIndex(where: { $0.id == layout.id }) { settings.layouts[index].name = name }
                    renaming = nil
                }
            }
        }
        .sheet(isPresented: $addsApps) { PlacesEditor(settings: settings, keeper: keeper) { addsApps = false } }
        .sheet(isPresented: $showsFullAccess, onDismiss: { Task { await windows.checkAccess() } }) { Themed(settings: settings) { FullAccessSheet(settings: settings) { showsFullAccess = false } } }
    }

    // MARK: Arranging

    private var arranging: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                ScenePreview(scene: windows.scene, options: settings.windowOptions, icon: keeper.icon)
                Segments(label: L("Windows"), choices: [(WindowLayout.same, L("All in one place")), (WindowLayout.shared, L("Next to one another"))], selection: $group)
                // Both groups take the same room, so that what is under them stays where it is.
                ZStack(alignment: .top) {
                    ForEach([WindowLayout.same, WindowLayout.shared], id: \.self) { layouts in
                        LayoutTiles(layouts: layouts, isChosen: { $0 == settings.layout }) { settings.layout = $0 }.opacity(layouts == group ? 1 : 0).disabled(layouts != group).accessibilityHidden(layouts != group)
                    }
                }
                Divide().padding(.horizontal, -Metrics.cardMargin)
                size.disabled(!settings.layout.hasSize).opacity(settings.layout.hasSize ? 1 : 0.45)
                HStack(spacing: 12) {
                    Text(verbatim: L("Space between the windows")).font(.system(size: 13, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Segments(label: L("Space between the windows"), choices: WindowLayout.gaps.map { ($0, String($0)) }, selection: $settings.gap).frame(width: Metrics.rowSegments)
                }
            }
        }
    }

    private var size: some View {
        VStack(spacing: 4) {
            slider(L("Width"), $settings.windowSize.width)
            slider(L("Height"), $settings.windowSize.height)
            HStack {
                Spacer()
                Button { if let size = windows.frontSize() { settings.windowSize = size } } label: { Text(verbatim: L("Take from the window behind this one")).font(.system(size: 12.5, weight: .medium)) }
                    .buttonStyle(WordButtonStyle())
            }
            .padding(.top, 2)
        }
    }

    private func slider(_ title: String, _ value: Binding<Double>) -> some View {
        HStack(spacing: 12) {
            Text(verbatim: title).font(.system(size: 13, weight: .medium)).lineLimit(1).minimumScaleFactor(0.75).frame(width: Metrics.sliderName, alignment: .leading)
            ThemeSlider(label: title, value: value, range: WindowLayout.Size.range)
            Text(verbatim: Fmt.percent(Int((value.wrappedValue * 100).rounded()))).font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(palette.secondary.color).frame(width: Metrics.sliderValue, alignment: .trailing)
        }
    }

    /// Nobody but macOS brings such a window back, and it wants to hear a yes first.
    private var fullScreen: some View {
        let note = windows.access == .full ? L("They come back to the desktop and stand with the others.")
            : WindowRights.isDivided ? L("They come back to the desktop and stand with the others. macOS asks about each such app first, and its permission lasts a day at most. With full access it never asks.")
            : L("They come back to the desktop and stand with the others. macOS allows it only with full access.")
        return Rows {
            ToggleRow(L("Full-screen windows too"), note, isOn: Binding(get: { settings.takesFullScreen }, set: { new in
                settings.takesFullScreen = new
                windows.forgetAnswers()
            }))
        }
    }

    // MARK: Programs with a place of their own

    private var places: some View {
        Part(title: L("Apps with a place of their own")) {
            Rows(hasSigns: true) {
                ForEach(settings.appPlaces) { place in
                    SettingsRow(title: place.app.name, sign: { ProgramIcon(image: keeper.icon(place.app.id), side: Metrics.icon) }) {
                        RowEnd(signs: [RowSign(symbol: "trash", title: L("Delete")) { settings.appPlaces.removeAll { $0.id == place.id } }]) {
                            PopUp(label: place.app.name, choices: Self.choices, selection: Binding(get: { place.layout }, set: { new in
                                if let index = settings.appPlaces.firstIndex(where: { $0.id == place.id }) { settings.appPlaces[index].layout = new }
                            }))
                        }
                    }
                    Divide()
                }
                SettingsRow(title: L("Choose several at once"), note: L("For example, the chat on the left and the notes on the right. The others stand as chosen above.")) { RowEnd(L("Add")) { addsApps = true } }
            }
        }
    }

    private static var choices: [(value: WindowLayout?, title: String)] { WindowLayout.same.map { ($0, $0.title) } + [(nil, L("Do not touch"))] }

    // MARK: Layouts

    private var layouts: some View {
        Part(title: L("Saved layouts")) {
            Rows(hasSigns: true) {
                ForEach(settings.layouts) { layout in
                    row(layout)
                    Divide()
                }
                SettingsRow(title: L("Remember how the windows stand now"), note: L("One button puts them back, for example after a restart")) { RowEnd(L("Remember"), isReady: !windows.isBusy) { keeper.rememberLayout() } }
                Divide()
                ToggleRow(L("Put back when displays change"), L("The last layout made with the same displays"), isOn: $settings.restoresLayouts)
            }
        }
    }

    private func row(_ layout: SavedLayout) -> some View {
        SettingsRow(title: layout.name, note: L("Windows: %1$ld, %2$@", layout.windows.count, Fmt.day(layout.date, short: true)), sign: { SignTile { Image(systemName: "rectangle.3.group").font(.system(size: 13, weight: .medium)) } }) {
            RowEnd(L("Put back"), isReady: !windows.isBusy, signs: [
                RowSign(symbol: "pencil", title: L("Rename…")) { renaming = layout },
                RowSign(symbol: "trash", title: L("Delete")) { settings.layouts.removeAll { $0.id == layout.id } },
            ]) { keeper.restore(layout) }
        }
    }

    // MARK: The full permission

    private var fullAccess: some View {
        let isFull = windows.access == .full
        return Part(title: L("Full access")) {
            Rows {
                SettingsRow(title: L("Not needed, but possible"), note: L("Windows move at once, and minimized and full-screen ones come along. macOS will warn you in strong words.")) {
                    RowEnd(L("How to turn it on"), isReady: !isFull) { showsFullAccess = true }
                }
                Divide()
                ToggleRow(L("Minimized windows too"), isOn: $settings.takesMinimized).disabled(!isFull)
            }
        }
    }
}

/// One place for several programs at once.
private struct PlacesEditor: View {
    @ObservedObject var settings: Settings
    let keeper: Housekeeper
    let close: () -> Void
    @UIState private var chosen: Set<String> = []
    @UIState private var layout: WindowLayout? = .left

    var body: some View {
        Themed(settings: settings) {
            SheetFace(title: L("Apps with a place of their own"), width: Metrics.editor) {
                LayoutTiles(layouts: WindowLayout.same, height: Metrics.sheetLayout, isChosen: { $0 == layout }) { layout = $0 }
                Rows { ToggleRow(L("Do not touch"), isOn: Binding(get: { layout == nil }, set: { layout = $0 ? nil : .left })) }.padding(.top, 10)
                ProgramPicker(apps: keeper.apps, chosen: $chosen, own: keeper.icon(AppsKeeper.own)).frame(height: Metrics.programs).padding(.top, 10)
                SheetButtons(action: L("Add"), isReady: !chosen.isEmpty, cancel: close) {
                    let own = chosen.contains(AppsKeeper.own) ? [AppRef(id: AppsKeeper.own, name: "Square Away")] : []
                    settings.appPlaces.removeAll { chosen.contains($0.id) }
                    settings.appPlaces += (ProgramPicker.refs(chosen, keeper.apps) + own).map { AppPlace(app: $0, layout: layout) }
                    close()
                }
            }
        }
    }
}

/// What can be done with the windows, always in view.
struct WindowsBar: View {
    @ObservedObject var settings: Settings
    let keeper: Housekeeper
    @ObservedObject var windows: WindowKeeper
    @ObservedObject var apps: AppsKeeper
    @ObservedObject var switcher: Switcher

    var body: some View {
        BottomBar(buttons: [
            apps.canBringBack || switcher.isAway ? Push(symbol: "eye", title: L("Show all")) { keeper.bringBack() } : Push(symbol: "eye.slash", title: L("Hide all"), isReady: !apps.open.subtracting(settings.untouched).isEmpty) { keeper.hideAll() },
            Push(symbol: "arrow.uturn.backward", title: L("Put back as it was"), isReady: windows.canUndo && !windows.isBusy) { keeper.undoArranging() },
            Push(symbol: "rectangle.3.group", title: L("Arrange windows"), isMain: true, isReady: !windows.isBusy) { keeper.arrange() },
        ])
    }
}
