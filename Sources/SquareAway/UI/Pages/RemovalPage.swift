// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import SwiftUI
import UniformTypeIdentifiers

/// Removes a program together with everything it has left on the Mac.
struct RemovalPage: View {
    let keeper: Housekeeper
    @ObservedObject var apps: AppsKeeper
    @ObservedObject var remover: Remover
    @UIState private var isTargeted = false
    @Environment(\.palette) private var palette

    var body: some View {
        Group {
            switch remover.phase {
            case .choosing: RemovalList(apps: apps, remover: remover)
            case .looking(let app): looking(app)
            case .found(let found), .removing(let found): FoundView(apps: apps, remover: remover, found: found)
            case .done(let report): DoneView(apps: apps, report: report)
            }
        }
        .overlay {
            if isTargeted {
                RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(palette.accent.color, style: StrokeStyle(lineWidth: 2, dash: [7, 5])).padding(-8).allowsHitTesting(false)
            }
        }
        // An app may be dropped anywhere on the page.
        .contentShape(Rectangle())
        .onDrop(of: [.fileURL], isTargeted: $isTargeted, perform: drop)
    }

    private func looking(_ app: InstalledApp) -> some View {
        VStack(spacing: 14) {
            ProgramIcon(image: apps.icon(app.id), side: Metrics.bigSign)
            Text(verbatim: L("Looking for everything %@ has left", app.name)).font(.system(size: 14, weight: .medium)).multilineTextAlignment(.center)
            ProgressView().controlSize(.small)
        }
        .frame(maxWidth: .infinity, minHeight: Metrics.wait)
    }

    private func drop(_ items: [NSItemProvider]) -> Bool {
        guard !remover.isBusy, let item = items.first(where: { $0.canLoadObject(ofClass: URL.self) }) else { return false }
        _ = item.loadObject(ofClass: URL.self) { url, _ in
            guard let url, url.pathExtension == "app" else { return }
            Task { @MainActor in
                guard let id = Bundle(url: url)?.bundleIdentifier else { return }
                let app = apps.installed.first { $0.url.path == url.path } ?? InstalledApp(id: id, name: AppTraits.shown(url), url: url)
                if id == AppsKeeper.own {
                    keeper.notices.show(L("I cannot uninstall myself. And I would rather not"), isTrouble: true)
                } else if Remover.isRemovable(app) {
                    remover.look(for: app, among: apps.installed)
                } else {
                    keeper.notices.show(L("%@ belongs to macOS and stays", app.name), isTrouble: true)
                }
            }
        }
        return true
    }
}

// MARK: - Which program

private struct RemovalList: View {
    private enum Order: Hashable { case name, size, use }

    @ObservedObject var apps: AppsKeeper
    @ObservedObject var remover: Remover
    @UIState private var search = ""
    @UIState private var order = Order.name
    @Environment(\.palette) private var palette

    private var shown: [InstalledApp] {
        let list = apps.installed.filter { Remover.isRemovable($0) && (search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)) }
        switch order {
        case .name: return list
        case .size: return list.sorted { (remover.facts[$0.id]?.size ?? 0) > (remover.facts[$1.id]?.size ?? 0) }
        case .use: return list.sorted { (remover.facts[$0.id]?.lastUse ?? .distantPast) < (remover.facts[$1.id]?.lastUse ?? .distantPast) }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: L("Choose an app or drop it here. I will find what it hides in the system and move everything to the Trash.")).font(.system(size: 13)).foregroundStyle(palette.secondary.color).lineSpacing(2).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4)
            HStack(spacing: 10) {
                SearchField(label: L("Search"), text: $search)
                Segments(label: L("Sort by"), choices: [(Order.name, L("Name")), (.size, L("Size")), (.use, L("Unused"))], selection: $order).frame(width: Metrics.wideSegments)
            }
            Card(padding: 0) {
                let list = shown
                if list.isEmpty {
                    Text(verbatim: L("Nothing found")).font(.system(size: 13)).foregroundStyle(palette.secondary.color).frame(maxWidth: .infinity, minHeight: Metrics.nothing)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(list) { app in
                            if app.id != list.first?.id { Divide() }
                            row(app)
                        }
                    }
                }
            }
        }
        .onAppear {
            // One of them may have gone to the Trash a moment ago.
            apps.lookAtInstalled()
            remover.measure(apps.installed.filter(Remover.isRemovable))
        }
        .onChange(of: apps.installed) { remover.measure(apps.installed.filter(Remover.isRemovable)) }
        .onDisappear { remover.stopMeasuring() }
    }

    private func row(_ app: InstalledApp) -> some View {
        let facts = remover.facts[app.id]
        return Button { remover.look(for: app, among: apps.installed) } label: {
            HStack(spacing: 12) {
                ProgramIcon(image: apps.icon(app.id), side: Metrics.removalIcon)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: app.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                    Text(verbatim: apps.open.contains(app.id) ? L("Open now") : facts?.lastUse.map { L("Opened: %@", Fmt.ago($0)) } ?? L("Never opened")).font(.system(size: 11.5)).foregroundStyle(palette.secondary.color).lineLimit(1)
                }
                Spacer(minLength: 8)
                Text(verbatim: facts?.size.map { Fmt.size($0) } ?? "…").font(.system(size: 12.5)).foregroundStyle(palette.secondary.color).monospacedDigit()
                Image(systemName: "chevron.forward").font(.system(size: 11, weight: .semibold)).foregroundStyle(palette.secondary.color).accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: Metrics.removalRow)
        }
        .buttonStyle(RowStyle())
    }

    private struct RowStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration) }

        private struct Face: View {
            let configuration: Configuration
            @Environment(\.palette) private var palette
            @UIState private var isHovered = false

            var body: some View {
                let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
                configuration.label
                    .background { if isHovered || configuration.isPressed { shape.fill((configuration.isPressed ? palette.buttonPressed : palette.button).color).padding(3) } }
                    .contentShape(Rectangle())
                    .onHover { isHovered = $0 }
            }
        }
    }
}

// MARK: - What it has left

private struct FoundView: View {
    let apps: AppsKeeper
    let remover: Remover
    let found: Remover.Found
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                ProgramIcon(image: apps.icon(found.app.id), side: Metrics.pairIcon)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: found.app.name).font(.system(size: 19, weight: .bold)).lineLimit(1).accessibilityAddTraits(.isHeader)
                    Text(verbatim: L("Found: %1$ld, %2$@", found.traces.count, Fmt.size(found.traces.compactMap(\.size).reduce(0, +)))).font(.system(size: 12.5)).foregroundStyle(palette.secondary.color).monospacedDigit()
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 4)
            if let trouble = remover.trouble { note(trouble) }
            ForEach(Trace.Kind.allCases, id: \.self) { kind in
                let traces = found.traces.filter { $0.kind == kind && !($0.isGuarded && $0.users.isEmpty) }
                if !traces.isEmpty { part(kind, traces) }
            }
            if !found.guarded.isEmpty { GuardedCard(traces: found.guarded) }
        }
    }

    private func note(_ trouble: Remover.Trouble) -> some View {
        Card {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Image(systemName: "exclamationmark.circle.fill").font(.system(size: 14, weight: .medium)).foregroundStyle(palette.accent.color).accessibilityHidden(true)
                Text(verbatim: trouble == .stillOpen ? L("Waiting for your answer: %@", found.app.name) : L("macOS did not let me take the app away, so I have not touched its files either. Try again, or drag it to the Trash yourself.")).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if trouble == .notRemoved { RowEnd(L("Show in Finder")) { Remover.show(found.traces.filter { $0.kind == .program }) } }
            }
        }
    }

    private func part(_ kind: Trace.Kind, _ traces: [Trace]) -> some View {
        Part(title: kind.title) {
            Rows {
                ForEach(traces) { trace in
                    if trace.id != traces.first?.id { Divide() }
                    TraceRow(trace: trace, isOn: Binding(get: { found.chosen.contains(trace.id) }, set: { remover.choose(trace, $0) }))
                }
            }
        }
        .disabled(remover.isBusy)
    }
}

extension Trace.Kind {
    var title: String {
        switch self {
        case .program: return L("Application")
        case .settings: return L("Settings")
        case .data: return L("Data")
        case .cache: return L("Cache")
        case .background: return L("Background helpers")
        case .logs: return L("Logs")
        }
    }
}

private struct TraceRow: View {
    let trace: Trace
    @Binding var isOn: Bool
    @Environment(\.palette) private var palette

    /// Why it is not chosen from the beginning.
    private var doubt: String? {
        if !trace.users.isEmpty { return L("Used by %@ too", Fmt.list(trace.users)) }
        return trace.isGuess ? L("Looks like its file too, but only you can tell") : nil
    }

    var body: some View {
        HStack(spacing: 11) {
            Button { isOn.toggle() } label: {
                let shape = RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(isOn ? palette.onText.color : .clear)
                    .frame(width: Metrics.mark, height: Metrics.mark)
                    .background { if isOn { shape.fill(palette.onFill) } else { shape.fill(palette.field.color) } }
                    .overlay { if !isOn { shape.strokeBorder(palette.secondary.color.opacity(0.7), lineWidth: 1) } }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(trace.isGuarded)
            .accessibilityRepresentation { Toggle(isOn: $isOn) { Text(verbatim: trace.url.lastPathComponent) } }
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: trace.url.lastPathComponent).font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
                Text(verbatim: doubt ?? Fmt.path(trace.url.deletingLastPathComponent().path))
                    .font(.system(size: 11.5)).foregroundStyle((doubt == nil ? palette.secondary : palette.accent).color).lineLimit(1).truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let size = trace.size { Text(verbatim: Fmt.size(size)).font(.system(size: 12)).foregroundStyle(palette.secondary.color).monospacedDigit().fixedSize() }
            RowSign(symbol: "magnifyingglass", title: L("Show in Finder")) { Remover.show([trace]) }
        }
        .frame(minHeight: Metrics.row)
        .help(trace.url.path)
    }
}

/// What macOS lets only the user take away, already selected in Finder with one click.
private struct GuardedCard: View {
    let traces: [Trace]
    @Environment(\.palette) private var palette

    var body: some View {
        Card(padding: 0) {
            SettingsRow(title: L("Guarded by macOS"), note: L("Only you can throw these folders away. I select them in Finder, and you press ⌘⌫."), sign: { SignTile { Image(systemName: "lock").font(.system(size: 13, weight: .medium)) } }) {
                RowEnd(L("Show in Finder")) { Remover.show(traces) }
            }
            .padding(.horizontal, Metrics.rowMargin)
            VStack(alignment: .leading, spacing: 3) {
                // Without a mark: a path can be copied from here.
                ForEach(traces) { Text(verbatim: ($0.url.path as NSString).abbreviatingWithTildeInPath).lineLimit(1).truncationMode(.middle).environment(\.layoutDirection, .leftToRight) }
            }
            .font(.system(size: 11.5))
            .foregroundStyle(palette.secondary.color)
            .textSelection(.enabled)
            .padding(.leading, 56)
            .padding(.trailing, 14)
            .padding(.bottom, 12)
        }
    }
}

// MARK: - Done

private struct DoneView: View {
    let apps: AppsKeeper
    let report: Remover.Report
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 16) {
            VStack(spacing: 9) {
                Image(systemName: "checkmark")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(palette.onText.color)
                    .frame(width: Metrics.bigSign, height: Metrics.bigSign)
                    .background(palette.onFill, in: Circle())
                    .padding(.bottom, 6)
                    .accessibilityHidden(true)
                Text(verbatim: report.isWhole ? L("%@ is gone. As if it had never been here", report.app.name) : L("Done")).font(.system(size: 17, weight: .bold)).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
                Text(verbatim: L("In the Trash: %1$ld, %2$@. Empty it yourself when you are sure. Until then everything can be put back.", report.count, Fmt.size(report.size)))
                    .font(.system(size: 13)).foregroundStyle(palette.secondary.color).multilineTextAlignment(.center).lineSpacing(2).frame(maxWidth: Metrics.words)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 26)
            .padding(.bottom, 6)
            if !report.left.isEmpty { GuardedCard(traces: report.left) }
        }
        .frame(maxWidth: .infinity)
    }
}

/// The bar under the page: how much is chosen, the way back and the button.
struct RemovalBar: View {
    @ObservedObject var remover: Remover

    var body: some View {
        switch remover.phase {
        case .choosing, .looking: EmptyView()
        case .found(let found):
            BottomBar(L("Chosen: %ld", found.picked.count), Fmt.size(found.picked.compactMap(\.size).reduce(0, +)), buttons: buttons(isReady: true, canRemove: !found.picked.isEmpty))
        case .removing:
            BottomBar(L("Into the Trash…"), buttons: buttons(isReady: false, canRemove: false))
        case .done(let report):
            BottomBar(L("In the Trash: %ld", report.count), Fmt.size(report.size), buttons: [
                Push(symbol: "trash", title: L("Open the Trash")) { Trash.open() },
                Push(symbol: "checkmark", title: L("Done"), isMain: true) { remover.back() },
            ])
        }
    }

    private func buttons(isReady: Bool, canRemove: Bool) -> [Push] {
        [Push(symbol: Loc.isRightToLeft ? "chevron.right" : "chevron.left", title: L("Back"), isReady: isReady) { remover.back() }, Push(symbol: "trash", title: L("Move to the Trash"), isMain: true, isReady: canRemove) { remover.remove() }]
    }
}
