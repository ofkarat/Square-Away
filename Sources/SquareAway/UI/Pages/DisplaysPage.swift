// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import SwiftUI

/// What is to be seen on which display, now and by itself.
struct DisplaysPage: View {
    @ObservedObject var settings: Settings
    let keeper: Housekeeper
    @ObservedObject var windows: WindowKeeper
    @ObservedObject var planner: Planner
    @UIState private var addsApps = false
    @UIState private var showsFullAccess = false
    @UIState private var edited: PlannedTask?
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.part) {
            if windows.access == .none { AccessCard(windows: windows) { showsFullAccess = true } }
            if Display.isMirrored { mirrored }
            VStack(alignment: .leading, spacing: Metrics.heading) {
                DisplayBoard(keeper: keeper, windows: windows)
                if windows.scene.displays.count > 1 { Text(verbatim: L("Click an app or drag it over, and its windows go to the other display.")).font(.system(size: 11.5)).foregroundStyle(palette.secondary.color).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4) }
            }
            arrival
            rules
            films
            homes
        }
        .task {
            if !DryRun.isOn { await windows.checkAccess() }
            // Windows come and go. While other windows cover this one, nobody is looking.
            while !Task.isCancelled {
                if !windows.isBusy, NSApp.occlusionState.contains(.visible) { await windows.look() }
                try? await Task.sleep(nanoseconds: 1_500_000_000)
            }
        }
        .onAppear { keeper.apps.lookAtInstalled() }
        .sheet(isPresented: $addsApps) { HomesEditor(settings: settings, keeper: keeper) { addsApps = false } }
        .sheet(item: $edited) { task in Themed(settings: settings) { RuleEditor(settings: settings, keeper: keeper, task: task, step: .with) { edited = nil } } }
        .sheet(isPresented: $showsFullAccess, onDismiss: { Task { await windows.checkAccess() } }) { Themed(settings: settings) { FullAccessSheet(settings: settings) { showsFullAccess = false } } }
    }

    private var mirrored: some View {
        Rows {
            SettingsRow(title: L("The displays show one and the same picture"), note: L("Turn off mirroring in the settings of macOS, and each of them gets windows of its own.")) {
                RowEnd(L("Open Settings")) { if let url = URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension") { NSWorkspace.shared.open(url) } }
            }
        }
    }

    private var arrival: some View {
        Part(title: L("How windows stand on the connected display")) {
            Segments(label: L("How windows stand on the connected display"), choices: Arrival.allCases.map { ($0, $0.title) }, selection: $settings.arrival)
        }
    }

    // MARK: Rules

    private var rules: some View {
        Part(title: L("When a display is connected")) {
            Rows {
                ForEach(planner.tasks.filter { $0.event?.kind == .displayAdded }) { task in
                    RuleRow(task: task, keeper: keeper) { edited = task }
                    Divide()
                }
                SettingsRow(title: L("Open something on it"), note: L("For example, the browser with the page where you watch films. The window goes to the display by itself.")) {
                    RowEnd(L("New rule")) { edited = PlannedTask(action: .open, apps: [], pages: [PageRef(address: "")], display: .connected, date: Date(), event: RuleEvent(kind: .displayAdded)) }
                }
            }
        }
    }

    // MARK: Films

    private var films: some View {
        let isFull = windows.access == .full, choices = DisplayTarget.choices(windows.scene.displays, with: settings.film).filter { $0 != .own }
        return Part(title: L("Films")) {
            Rows {
                ToggleRow(L("Full screen goes to the connected display"), L("Choose a film in the browser on the Mac and press the full-screen button of its player: the film appears on the connected display. After it the window comes back to the Mac."),
                          isOn: Binding(get: { isFull && settings.film != nil }, set: { settings.film = $0 ? .connected : nil })).disabled(!isFull)
                if choices.count > 1 {
                    Divide()
                    SettingsRow(title: L("Which display")) { RowEnd { PopUp(label: L("Which display"), choices: choices.map { ($0, $0.title) }, selection: Binding(get: { settings.film ?? .connected }, set: { settings.film = $0 })) } }.disabled(!isFull || settings.film == nil)
                }
                if !isFull {
                    Divide()
                    SettingsRow(title: L("Full access is needed for it"), note: L("Without it macOS lets nobody take a window out of full screen.")) { RowEnd(L("How to turn it on")) { showsFullAccess = true } }
                }
            }
        }
    }

    // MARK: Programs with a display of their own

    private var homes: some View {
        Part(title: L("Apps with a display of their own")) {
            Rows(hasSigns: true) {
                ForEach(settings.homes) { home in
                    SettingsRow(title: home.app.name, sign: { ProgramIcon(image: keeper.icon(home.app.id), side: Metrics.icon) }) {
                        RowEnd(signs: [RowSign(symbol: "trash", title: L("Delete")) { keeper.setHome([home.app], nil) }]) {
                            PopUp(label: home.app.name, choices: DisplayTarget.choices(windows.scene.displays, with: home.display).map { ($0, $0.title) }, selection: Binding(get: { home.display }, set: { keeper.setHome([home.app], $0) }))
                        }
                    }
                    Divide()
                }
                SettingsRow(title: L("Choose several at once"), note: L("They go there as soon as the display is connected or the app opens.")) { RowEnd(L("Add")) { addsApps = true } }
            }
        }
    }
}

/// One display for several programs at once.
private struct HomesEditor: View {
    @ObservedObject var settings: Settings
    let keeper: Housekeeper
    let close: () -> Void
    @UIState private var chosen: Set<String> = []
    @UIState private var display = DisplayTarget.connected

    var body: some View {
        Themed(settings: settings) {
            SheetFace(title: L("Apps with a display of their own"), width: Metrics.editor) {
                Rows { SettingsRow(title: L("Which display")) { RowEnd { PopUp(label: L("Which display"), choices: DisplayTarget.choices(Display.all()).map { ($0, $0.title) }, selection: $display) } } }
                ProgramPicker(apps: keeper.apps, chosen: $chosen).frame(height: Metrics.texts).padding(.top, 10)
                SheetButtons(action: L("Add"), isReady: !chosen.isEmpty, cancel: close) {
                    keeper.setHome(ProgramPicker.refs(chosen, keeper.apps), display)
                    close()
                }
            }
        }
    }
}

// MARK: - The board

/// The displays next to one another, as they are arranged in macOS, with the programs on them.
private struct DisplayBoard: View {
    private struct Dragged: Equatable { let app: String, display: String }

    let keeper: Housekeeper
    @ObservedObject var windows: WindowKeeper
    @UIState private var dragged: Dragged?
    @UIState private var shift = CGSize.zero
    /// Where the cards are, and the one under the pointer.
    @UIState private var places: [String: CGRect] = [:]
    @UIState private var goal: String?
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Metrics.cardCorner, style: .continuous) }
    private var animation: Animation? { reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.15) }

    var body: some View {
        let displays = windows.scene.displays.sorted { ($0.area.frame.minX, $0.area.frame.minY) < ($1.area.frame.minX, $1.area.frame.minY) }
        VStack(spacing: Metrics.gap) {
            // Two side by side, the next ones under them.
            ForEach(Array(stride(from: 0, to: max(1, displays.count), by: 2)), id: \.self) { start in
                HStack(alignment: .top, spacing: Metrics.gap) {
                    ForEach(displays.dropFirst(start).prefix(2)) { card($0, displays) }
                    if displays.count < 2 { missing }
                }
                .fixedSize(horizontal: false, vertical: true)
                .zIndex(displays.dropFirst(start).prefix(2).contains { $0.id == dragged?.display } ? 1 : 0)
            }
        }
        .coordinateSpace(.named("board"))
        // Left is left in every language.
        .environment(\.layoutDirection, .leftToRight)
        .animation(dragged == nil ? animation : nil, value: windows.scene)
    }

    private func card(_ display: Display, _ displays: [Display]) -> some View {
        let programs = windows.scene.programs(on: display.id) { keeper.apps.name($0) ?? $0 }, isGoal = goal == display.id, size = display.area.frame.size
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                SignTile { Image(systemName: display.symbol).font(.system(size: 13, weight: .medium)) }
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: display.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(verbatim: "\(Int(size.width)) × \(Int(size.height))").font(.system(size: 11.5)).foregroundStyle(palette.secondary.color)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            if programs.isEmpty {
                Text(verbatim: L("Nothing is open here")).font(.system(size: 12.5)).foregroundStyle(palette.secondary.color).multilineTextAlignment(.center).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: Metrics.boardTile), spacing: Metrics.programGap, alignment: .top)], spacing: Metrics.programGap) {
                    ForEach(programs) { tile($0, display, displays) }
                }
            }
        }
        .padding(Metrics.cardMargin)
        .frame(maxWidth: .infinity, minHeight: Metrics.board, maxHeight: .infinity, alignment: .top)
        .background(palette.card.color, in: shape)
        .overlay(shape.strokeBorder((isGoal ? palette.accent : palette.line).color, lineWidth: isGoal ? 2 : 1))
        .background(GeometryReader { area in Color.clear.onChange(of: area.frame(in: .named("board")), initial: true) { _, new in places[display.id] = new } })
        .zIndex(dragged?.display == display.id ? 1 : 0)
    }

    private func tile(_ program: WindowKeeper.Scene.Program, _ display: Display, _ displays: [Display]) -> some View {
        let me = Dragged(app: program.id, display: display.id), isDragged = dragged == me, next = Display.next(after: display.id, displays)
        return BoardTile(program: program, image: keeper.icon(program.id), isLifted: isDragged)
            .offset(isDragged ? shift : .zero)
            .zIndex(isDragged ? 1 : 0)
            .onTapGesture { if let next { send(program, display, next) } }
            .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .named("board")).onChanged { drag in
                guard displays.count > 1 else { return }
                (dragged, shift) = (me, drag.translation)
                goal = places.first { $0.key != display.id && $0.value.contains(drag.location) }?.key
            }.onEnded { _ in
                let there = displays.first { $0.id == goal }
                withAnimation(animation) { (dragged, shift, goal) = (nil, .zero, nil) }
                if let there { send(program, display, there) }
            })
            .contextMenu {
                ForEach(displays.filter { $0.id != display.id }) { other in Button { send(program, display, other) } label: { Text(verbatim: L("Move to: %@", other.title)) } }
                Divider()
                Button { keeper.setHome([AppRef(id: program.id, name: program.name)], display.target) } label: { Text(verbatim: L("Always here")) }
            }
            .help(next.map { L("Move to: %@", $0.title) } ?? program.name)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: program.name))
            .accessibilityHint(Text(verbatim: next.map { L("Move to: %@", $0.title) } ?? ""))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { if let next { send(program, display, next) } }
    }

    private func send(_ program: WindowKeeper.Scene.Program, _ from: Display, _ to: Display) {
        guard !windows.isBusy else { return }
        keeper.send([(.programs([program.id], from: from.id), to.target)])
    }

    /// The place of the display that is not there yet.
    private var missing: some View {
        VStack(spacing: 7) {
            Image(systemName: "display").font(.system(size: 24, weight: .medium)).foregroundStyle(palette.accent.color).padding(.bottom, 2)
            Text(verbatim: L("Connect a display")).font(.system(size: 13, weight: .semibold))
            Text(verbatim: L("It will appear here by itself.")).font(.system(size: 12)).foregroundStyle(palette.secondary.color)
        }
        .multilineTextAlignment(.center)
        .padding(Metrics.cardMargin)
        .frame(maxWidth: .infinity, minHeight: Metrics.board, maxHeight: .infinity)
        .overlay(shape.strokeBorder(palette.secondary.color.opacity(0.5), style: StrokeStyle(lineWidth: 1.4, dash: [6, 5])))
        .accessibilityElement(children: .combine)
    }
}

/// A program on a display: its icon, how many windows it has there, and whether one of them is in full screen.
private struct BoardTile: View {
    let program: WindowKeeper.Scene.Program
    let image: NSImage
    let isLifted: Bool
    @Environment(\.palette) private var palette
    @UIState private var isHovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        VStack(spacing: 5) {
            ProgramPicture(image: image, side: Metrics.boardIcon)
                .overlay(alignment: .topTrailing) { if program.count > 1 { mark { Text(verbatim: "\(program.count)").font(.system(size: 10, weight: .bold)).monospacedDigit() }.offset(x: 7, y: -5) } }
                .overlay(alignment: .bottomTrailing) { if program.isWhole { mark { Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 8, weight: .bold)) }.offset(x: 7, y: 4) } }
            Text(verbatim: program.name).font(.system(size: 11)).multilineTextAlignment(.center).lineLimit(2).frame(height: Metrics.boardName, alignment: .top)
        }
        .padding(.top, 8)
        .padding(.bottom, 3)
        .padding(.horizontal, 3)
        .frame(maxWidth: .infinity)
        .background { if isLifted || isHovered { shape.fill((isLifted ? palette.trackSelected : palette.button).color).shadow(color: .black.opacity(isLifted ? 0.25 : 0), radius: 6, y: 3) } }
        .contentShape(shape)
        .onHover { isHovered = $0 }
    }

    private func mark<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content().foregroundStyle(palette.text.color).padding(.horizontal, 4).frame(minWidth: Metrics.mark, minHeight: Metrics.mark).background(palette.panel.color, in: Capsule()).overlay(Capsule().strokeBorder(palette.line.color, lineWidth: 1))
    }
}

extension WindowKeeper.Scene {
    struct Program: Identifiable, Equatable {
        let id: String
        let name: String
        var count = 1
        var isWhole: Bool
    }

    /// The programs with windows on a display, by their names: so nothing jumps when another one comes to the front.
    func programs(on display: String, name: (String) -> String) -> [Program] {
        guard let number = displays.firstIndex(where: { $0.id == display }) else { return [] }
        var found: [String: Program] = [:]
        for window in windows where window.display == number && window.app != AppsKeeper.own {
            if found[window.app] == nil { found[window.app] = Program(id: window.app, name: name(window.app), isWhole: window.isWhole) } else {
                found[window.app]?.count += 1
                if window.isWhole { found[window.app]?.isWhole = true }
            }
        }
        return found.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

extension Display {
    var title: String { isBuiltIn ? L("The Mac's display") : name }
    var symbol: String { isBuiltIn ? "laptopcomputer" : "display" }
}

extension DisplayTarget {
    var title: String {
        switch self {
        case .own: return L("The Mac's display")
        case .connected: return L("The connected display")
        case .named(_, let name): return name
        }
    }
}

extension Arrival {
    var title: String {
        switch self {
        case .fill: return L("Fill")
        case .center: return L("Center")
        case .same: return L("As they are")
        }
    }
}

/// What can be done with all of it at once.
struct DisplaysBar: View {
    let keeper: Housekeeper
    @ObservedObject var windows: WindowKeeper

    var body: some View {
        let count = windows.scene.displays.count
        BottomBar(L("Displays: %ld", count), buttons: [
            Push(symbol: "arrow.uturn.backward", title: L("Put back as it was"), isReady: windows.canUndo && !windows.isBusy) { keeper.undoArranging() },
            Push(symbol: "arrow.left.arrow.right", title: L("Swap the displays"), isMain: true, isReady: count > 1 && !windows.isBusy) { keeper.swapDisplays() },
        ])
    }
}
