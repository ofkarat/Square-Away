// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import SwiftUI

/// The panel of the menu bar: the few things that are needed at once and often, in the order the user has chosen.
struct PanelView: View {
    @ObservedObject var settings: Settings
    let keeper: Housekeeper
    /// Nil: the main window as it was. Every button closes the panel by itself where that makes sense.
    var openWindow: (Page?) -> Void = { _ in }
    var close: () -> Void = {}

    var body: some View {
        Themed(settings: settings) {
            Face(settings: settings, keeper: keeper, apps: keeper.apps, windows: keeper.windows, folders: keeper.folders, switcher: keeper.switcher, planner: keeper.planner, notices: keeper.notices, openWindow: openWindow, close: close)
                .modifier(OwnTheme(theme: settings.panel.theme.flatMap(AppTheme.init)))
        }
    }

    /// The panel may have another theme than the window.
    private struct OwnTheme: ViewModifier {
        let theme: AppTheme?
        @Environment(\.palette) private var palette
        @Environment(\.colorScheme) private var scheme

        func body(content: Content) -> some View {
            let own = theme.map { Palette($0, increased: palette.increased, opaque: palette.opaque) } ?? palette
            content
                .environment(\.palette, own)
                .environment(\.colorScheme, theme.map { $0.isDark ? .dark : .light } ?? scheme)
                .foregroundStyle(own.text.color)
                .tint(own.accent.color)
        }
    }

    private struct Face: View {
        @ObservedObject var settings: Settings
        let keeper: Housekeeper
        @ObservedObject var apps: AppsKeeper
        @ObservedObject var windows: WindowKeeper
        @ObservedObject var folders: FolderKeeper
        @ObservedObject var switcher: Switcher
        @ObservedObject var planner: Planner
        @ObservedObject var notices: Notices
        let openWindow: (Page?) -> Void
        let close: () -> Void
        /// The block whose question is open.
        @UIState private var asks: PanelBlock?
        /// The most lines the open programs have needed since the panel was opened: when one of them quits, nothing jumps up.
        @UIState private var programLines = 1
        @Environment(\.palette) private var palette

        private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Metrics.panelCorner, style: .continuous) }

        var body: some View {
            ViewThatFits(in: .vertical) {
                blocks
                // With many sets and blocks it may be higher than the screen. A scroll bar would take its room from the blocks.
                ScrollView(.vertical) { blocks }.scrollIndicators(.never).scrollBounceBehavior(.basedOnSize)
            }
            .frame(width: Metrics.panel)
            .background(ThemeBackground())
            .clipShape(shape)
            .overlay(shape.strokeBorder(palette.line.color, lineWidth: 1))
            .background(shape.inset(by: 1).fill(.black).shadow(color: .black.opacity(0.4), radius: 16, y: 8))
            .onAppear { if apps.installed.isEmpty { apps.lookAtInstalled() } }
            .task {
                // Only the block with the displays wants to know where the windows are.
                while !Task.isCancelled, settings.panel.on.contains(.displays) {
                    if NSScreen.screens.count > 1 || windows.scene.displays.count > 1, !windows.isBusy { await windows.look() }
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                }
            }
        }

        private var blocks: some View {
            VStack(alignment: .leading, spacing: 8) {
                if settings.panel.hasHeader { header }
                ForEach(settings.panel.shown, id: \.self) { block($0) }
                // The way back is never missing.
                if switcher.isAway, settings.panel.on.isDisjoint(with: [.swap, .hiding]) { block(.swap) }
                if let notice = notices.notice {
                    Text(verbatim: notice.text)
                        .font(.system(size: 12))
                        .foregroundStyle(palette.secondary.color)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 4)
                }
            }
            .padding(Metrics.panelMargin)
            .fixedSize(horizontal: false, vertical: true)
        }

        private var header: some View {
            HStack(spacing: 6) {
                AppIconView(icon: settings.icon, side: Metrics.panelIcon)
                Text(verbatim: "Square Away").font(.system(size: 13.5, weight: .semibold)).lineLimit(1).accessibilityAddTraits(.isHeader)
                Spacer()
                round("macwindow", L("Open Window")) { openWindow(nil) }
                round("gearshape", L("Settings")) { openWindow(.settings) }
            }
            .padding(.leading, 4)
            .padding(.bottom, 1)
        }

        private func round(_ symbol: String, _ title: String, _ action: @escaping () -> Void) -> some View {
            Button(action: action) { Image(systemName: symbol).font(.system(size: 13, weight: .medium)) }
                .buttonStyle(RoundButtonStyle())
                .help(title)
                .accessibilityLabel(Text(verbatim: title))
        }

        private var canShow: Bool { apps.canBringBack || switcher.isAway }

        // MARK: Blocks

        @ViewBuilder private func block(_ block: PanelBlock) -> some View {
            switch block {
            case .hiding:
                HStack(spacing: 8) {
                    DeedTile(symbol: "eye.slash", title: L("Hide all"), isMain: !canShow) { close(); keeper.hideAll(me: true) }
                    DeedTile(symbol: "eye", title: L("Show all"), isMain: canShow) { keeper.bringBack() }.disabled(!canShow)
                }
            case .swap: wide(switcher.isAway ? "arrow.uturn.backward" : "arrow.left.arrow.right", switcher.isAway ? L("Bring everything back") : L("Quick switch"), isMain: switcher.isAway) { close(); keeper.swap() }
            case .open: open
            case .sets: if !settings.sets.isEmpty { sets }
            case .windows:
                PanelCard(title: L("Arrange windows")) {
                    LayoutTiles(layouts: settings.panel.tiles, height: Metrics.smallLayout, isNamed: false, isChosen: { $0 == settings.layout }) { close(); keeper.arrange($0) }.disabled(windows.isBusy)
                }
            case .displays: if windows.scene.displays.count > 1 { displays }
            case .layouts:
                if !settings.layouts.isEmpty {
                    PanelCard(title: L("Saved layouts")) {
                        VStack(spacing: 8) {
                            ForEach(settings.layouts) { layout in
                                HStack(spacing: 7) {
                                    Text(verbatim: layout.name).font(.system(size: 13, weight: .medium)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                                    PushButton(push: Push(title: L("Put back"), isReady: !windows.isBusy) { close(); keeper.restore(layout) }, height: Metrics.panelButton).frame(width: 2 * Metrics.panelPair + Metrics.signGap)
                                }
                            }
                        }
                    }
                }
            case .folders: tidying
            case .closing:
                question(.closing, "xmark.square", L("Quit all apps"), L("Quit all"), isReady: !apps.open.isEmpty) { keeper.perform(.closeOthers, []) }
            case .next: if let task = planner.next { nearest(task) }
            }
        }

        private func wide(_ symbol: String, _ title: String, isMain: Bool = false, isReady: Bool = true, _ action: @escaping () -> Void) -> some View {
            PushButton(push: Push(symbol: symbol, title: title, isMain: isMain, isReady: isReady, action: action), height: Metrics.panelWide)
        }

        /// A button that asks once more before it does something. The question takes the place of the button.
        @ViewBuilder private func question(_ block: PanelBlock, _ symbol: String, _ title: String, _ yes: String, isReady: Bool, _ action: @escaping () -> Void) -> some View {
            if asks == block, isReady {
                ButtonRow(buttons: [Push(title: L("Cancel")) { asks = nil }, Push(title: yes, isMain: true) { asks = nil; action() }], height: Metrics.panelWide)
            } else {
                wide(symbol, title, isReady: isReady) { asks = block }
            }
        }

        @ViewBuilder private var tidying: some View {
            switch folders.phase {
            case .idle: question(.folders, "folder", L("Tidy all folders"), L("Tidy up"), isReady: !settings.places.isEmpty || !settings.rules.isEmpty) { folders.tidy(settings.folderView, places: settings.places, rules: settings.rules) }
            case .looking(let count): wide("folder", L("Looking: %ld", count), isReady: false) {}
            case .writing: wide("folder", L("Putting in order"), isReady: false) {}
            case .restoring: wide("folder", L("Putting back"), isReady: false) {}
            }
        }

        /// The open programs: a click brings one to the front.
        private var open: some View {
            let list = apps.installed.filter { apps.open.contains($0.id) }, inLine = 7, gap: CGFloat = 6
            return PanelCard(title: L("Open apps")) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: inLine), spacing: gap) {
                    ForEach(list) { app in
                        Button { close(); Task { await apps.bringForward(app.id) } } label: {
                            ProgramIcon(image: apps.icon(app.id), side: Metrics.icon).opacity(apps.hidden.contains(app.id) ? 0.45 : 1).frame(maxWidth: .infinity, minHeight: Metrics.panelProgram).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(app.name)
                        .accessibilityLabel(Text(verbatim: app.name))
                        .contextMenu {
                            Button { keeper.perform(.hide, [app.ref]) } label: { Text(verbatim: L("Hide")) }
                            Button { keeper.perform(.close, [app.ref]) } label: { Text(verbatim: L("Quit")) }
                        }
                    }
                }
                .frame(minHeight: CGFloat(programLines) * (Metrics.panelProgram + gap) - gap, alignment: .top)
                .overlay(alignment: .topLeading) { if apps.open.isEmpty { Text(verbatim: L("No apps are open. Silence")).font(.system(size: 12.5)).foregroundStyle(palette.secondary.color).frame(minHeight: Metrics.panelProgram) } }
            }
            .onChange(of: list.count, initial: true) { programLines = max(programLines, (list.count + inLine - 1) / inLine) }
        }

        /// What stands on which display: a click sends a program to the next one.
        private var displays: some View {
            let all = windows.scene.displays
            return PanelCard(title: L("Displays")) {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(all) { display in
                        let programs = windows.scene.programs(on: display.id) { apps.name($0) ?? $0 }, next = Display.next(after: display.id, all)
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 7) {
                                Image(systemName: display.symbol).font(.system(size: 11.5, weight: .medium)).foregroundStyle(palette.accent.color).frame(width: Metrics.mark)
                                Text(verbatim: display.title).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                            }
                            if programs.isEmpty {
                                Text(verbatim: L("Nothing is open here")).font(.system(size: 12)).foregroundStyle(palette.secondary.color).frame(minHeight: Metrics.panelProgram)
                            } else {
                                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 6) {
                                    ForEach(programs) { program in
                                        Button { if let next { keeper.send([(.programs([program.id], from: display.id), next.target)]) } } label: {
                                            ProgramIcon(image: apps.icon(program.id), side: Metrics.icon).frame(maxWidth: .infinity, minHeight: Metrics.panelProgram).contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                        .help(program.name + ". " + (next.map { L("Move to: %@", $0.title) } ?? ""))
                                        .accessibilityLabel(Text(verbatim: program.name))
                                    }
                                }
                                .disabled(windows.isBusy)
                            }
                        }
                    }
                }
            }
        }

        // MARK: Sets

        private var sets: some View {
            VStack(alignment: .leading, spacing: 8) {
                switch settings.panel.setStyle {
                case .full: ForEach(settings.sets) { full($0) }
                case .name: LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 2), spacing: 8) { ForEach(settings.sets) { named($0) } }
                case .icon: LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 6), spacing: 8) { ForEach(settings.sets) { sign($0) } }
                }
            }
        }

        private func surface(_ set: AppSet, _ radius: CGFloat, isBare: Bool = false) -> SetSurface {
            SetSurface(look: set.look, radius: radius, hasFrame: settings.panel.framesSets || set.look.hasFrame, hasFill: settings.panel.fillsSets || set.look.hasFill, isBare: isBare)
        }

        /// The set with its programs and a button for each of the two things to do.
        private func full(_ set: AppSet) -> some View {
            HStack(spacing: 9) {
                SetBadge(look: set.look, side: Metrics.panelBadge)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: set.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                    if !set.apps.isEmpty { IconRow(apps: set.apps, keeper: apps, side: 16, most: 3) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                let buttons = [
                    Push(title: L("Open"), isReady: keeper.canOpen(set)) { keeper.open(set) },
                    Push(title: L("Quit"), isReady: keeper.canClose(set)) { keeper.close(set) },
                ]
                HStack(spacing: Metrics.signGap) {
                    ForEach(buttons.indices, id: \.self) { PushButton(push: buttons[$0], height: Metrics.panelButton, scale: Fit.scale(buttons.map(\.width), in: Metrics.panelPair)).frame(width: Metrics.panelPair) }
                }
            }
            .padding(10)
            .modifier(surface(set, 14))
        }

        private func named(_ set: AppSet) -> some View {
            press(set) {
                HStack(spacing: 8) {
                    SetBadge(look: set.look, side: Metrics.nameBadge)
                    Text(verbatim: set.name).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(8)
                .modifier(surface(set, 12))
            }
        }

        private func sign(_ set: AppSet) -> some View {
            press(set) { SetBadge(look: set.look, side: Metrics.bareBadge).padding(4).modifier(surface(set, 13, isBare: true)).frame(maxWidth: .infinity) }.help(set.name)
        }

        /// One click does what the set is for; everything else is in the menu.
        private func press<Content: View>(_ set: AppSet, @ViewBuilder _ content: @escaping () -> Content) -> some View {
            Button { keeper.press(set) } label: {
                content().overlay(alignment: .bottomTrailing) { if keeper.isWhole(set) { Circle().fill(palette.accent.color).frame(width: Metrics.dot, height: Metrics.dot).overlay(Circle().strokeBorder(palette.panel.color, lineWidth: 1.5).padding(-1.5)).padding(5).accessibilityHidden(true) } }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: set.name))
            .contextMenu {
                Button { keeper.open(set) } label: { Text(verbatim: L("Open")) }
                Button { keeper.close(set) } label: { Text(verbatim: L("Quit")) }
                Button { keeper.leave(only: set) } label: { Text(verbatim: L("Leave only it")) }
            }
        }

        private func nearest(_ task: PlannedTask) -> some View {
            Button { keeper.choice.tab = .plan; openWindow(.apps) } label: {
                HStack(spacing: 8) {
                    Image(systemName: "clock").font(.system(size: 12, weight: .medium)).foregroundStyle(palette.accent.color)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: PlanTab.title(task, keeper)).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                        Text(verbatim: PlanTab.note(task)).font(.system(size: 11.5)).foregroundStyle(palette.secondary.color).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

/// A block of the panel.
private struct PanelCard<Content: View>: View {
    var title: String?
    @ViewBuilder var content: () -> Content
    @Environment(\.palette) private var palette

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.blockCorner, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            if let title { Heading(title).padding(.leading, 1).padding(.bottom, 8) }
            content()
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.card.color, in: shape)
        .overlay(shape.strokeBorder(palette.line.color, lineWidth: 1))
    }
}

/// A square button that does something at once: a sign and a word under it.
private struct DeedTile: View {
    let symbol: String
    let title: String
    var isMain = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 18, weight: .medium)).frame(height: Metrics.panelSign)
                Text(verbatim: title).font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.75)
            }
        }
        .buttonStyle(Style(isMain: isMain))
    }

    private struct Style: ButtonStyle {
        let isMain: Bool
        func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, isMain: isMain) }
    }

    private struct Face: View {
        let configuration: ButtonStyleConfiguration
        let isMain: Bool
        @Environment(\.palette) private var palette
        @Environment(\.isEnabled) private var isEnabled
        @UIState private var isHovered = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: Metrics.blockCorner, style: .continuous)
            configuration.label
                .foregroundStyle((!isEnabled ? palette.secondary : isMain ? palette.onText : palette.text).color)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: Metrics.panelTile)
                .background {
                    if isMain, isEnabled {
                        shape.fill(palette.onFill).brightness(configuration.isPressed ? -0.07 : isHovered ? 0.035 : 0)
                    } else {
                        shape.fill((isEnabled && configuration.isPressed ? palette.buttonPressed : isEnabled && isHovered ? palette.buttonHover : palette.card).color)
                    }
                }
                .overlay { if !isMain || !isEnabled { shape.strokeBorder(palette.line.color, lineWidth: 1) } }
                .contentShape(shape)
                .onHover { isHovered = $0 }
        }
    }
}
