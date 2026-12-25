// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import SwiftUI

/// The icon of a program.
struct ProgramIcon: View {
    let image: NSImage
    let side: CGFloat
    var body: some View { Image(nsImage: image).resizable().interpolation(.high).frame(width: side, height: side).accessibilityHidden(true) }
}

/// A large one. An icon has an empty margin of its own: here the picture itself is as large as "side".
struct ProgramPicture: View {
    let image: NSImage
    let side: CGFloat
    var body: some View { ProgramIcon(image: image, side: (side * 1.22).rounded()).frame(width: side, height: side) }
}

/// The icons of several programs in a row, and how many more there are.
struct IconRow: View {
    let apps: [AppRef]
    let keeper: AppsKeeper
    let side: CGFloat
    var most = 8
    @Environment(\.palette) private var palette

    var body: some View {
        let rest = apps.count - most
        HStack(spacing: side * 0.18) {
            ForEach(apps.prefix(rest == 1 ? most + 1 : most)) { ProgramIcon(image: keeper.icon($0.id), side: side).help($0.name) }
            if rest > 1 {
                Text(verbatim: "+\(rest)").font(.system(size: max(10.5, side * 0.42), weight: .semibold)).foregroundStyle(palette.secondary.color).monospacedDigit().fixedSize()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: Fmt.list(apps.map(\.name))))
    }
}

/// A program to choose with one click.
struct AppTile: View {
    let name: String
    let image: NSImage
    let isChosen: Bool
    /// Out of sight, but open.
    var isHidden = false
    let action: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ProgramPicture(image: image, side: Metrics.programIcon)
                    .opacity(isHidden ? 0.45 : 1)
                    .overlay(alignment: .topTrailing) { if isChosen { mark("checkmark", palette.onText.color).background(palette.onFill, in: Circle()).offset(x: 4, y: -5) } }
                    .overlay(alignment: .bottomTrailing) { if isHidden { mark("eye.slash", palette.text.color).background(palette.panel.color, in: Circle()).offset(x: 4, y: 3) } }
                Text(verbatim: name)
                    .font(.system(size: 11.5, weight: isChosen ? .semibold : .regular))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .frame(height: Metrics.programName, alignment: .top)
            }
            .padding(.top, 10)
            .padding(.bottom, 5)
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(TileStyle(isChosen: isChosen))
        .accessibilityLabel(Text(verbatim: name))
        .accessibilityValue(Text(verbatim: isHidden ? L("Hidden") : ""))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .help(name)
    }

    private func mark(_ symbol: String, _ color: Color) -> some View {
        Image(systemName: symbol).font(.system(size: 9, weight: .bold)).foregroundStyle(color).frame(width: Metrics.mark, height: Metrics.mark)
    }

    private struct TileStyle: ButtonStyle {
        let isChosen: Bool
        func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, isChosen: isChosen) }
    }

    private struct Face: View {
        let configuration: ButtonStyleConfiguration
        let isChosen: Bool
        @Environment(\.palette) private var palette
        @UIState private var isHovered = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
            configuration.label
                .background { if isChosen { shape.fill(palette.chosen.color) } else if isHovered || configuration.isPressed { shape.fill((configuration.isPressed ? palette.buttonPressed : palette.button).color) } }
                .contentShape(shape)
                .onHover { isHovered = $0 }
        }
    }
}

/// All programs of the Mac to choose from, for a sheet. As high as its place.
struct ProgramPicker: View {
    @ObservedObject var apps: AppsKeeper
    @Binding var chosen: Set<String>
    /// The icon of Square Away, where it is one of the programs.
    var own: NSImage?
    /// The panel around it has a frame of its own.
    var isBare = false
    @UIState private var search = ""
    @Environment(\.palette) private var palette

    private var shown: [InstalledApp] {
        let all = own == nil ? apps.installed : (apps.installed + [InstalledApp(id: AppsKeeper.own, name: "Square Away", url: Bundle.main.bundleURL)]).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return search.isEmpty ? all : all.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }

    /// For all programs at once, or for those the search has found.
    private var buttons: [Push] {
        let ids = Set(shown.map(\.id)), isAll = search.isEmpty
        return [
            Push(title: L("Choose all"), isReady: !ids.isSubset(of: chosen)) { chosen.formUnion(ids) },
            // A chosen program may not be on this Mac any more: it goes with the others.
            Push(title: L("Choose none"), isReady: isAll ? !chosen.isEmpty : !ids.isDisjoint(with: chosen)) { if isAll { chosen = [] } else { chosen.subtract(ids) } },
        ]
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous), margin: CGFloat = isBare ? 2 : 6
        VStack(spacing: 8) {
            HStack(spacing: Metrics.gap) {
                let buttons = buttons, scale = Fit.scale(buttons.map(\.width), in: Metrics.choice)
                SearchField(label: L("Search"), text: $search)
                ForEach(buttons.indices, id: \.self) { PushButton(push: buttons[$0], height: Metrics.input, scale: scale).frame(width: Metrics.choice) }
            }
            ScrollView(.vertical) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: Metrics.program), spacing: Metrics.programGap)], spacing: Metrics.programGap) {
                    ForEach(shown) { app in
                        AppTile(name: app.name, image: own.flatMap { app.id == AppsKeeper.own ? $0 : nil } ?? apps.icon(app.id), isChosen: chosen.contains(app.id)) {
                            if chosen.contains(app.id) { chosen.remove(app.id) } else { chosen.insert(app.id) }
                        }
                    }
                }
                .padding(margin)
            }
            .background { if !isBare { shape.fill(palette.field.color.opacity(0.5)) } }
            .overlay { if !isBare { shape.strokeBorder(palette.line.color, lineWidth: 1) } }
            .overlay { if shown.isEmpty { Text(verbatim: L("Nothing found")).font(.system(size: 13)).foregroundStyle(palette.secondary.color) } }
        }
        .onAppear { apps.lookAtInstalled() }
    }

    /// The chosen programs with their names.
    static func refs(_ chosen: Set<String>, _ apps: AppsKeeper) -> [AppRef] { apps.installed.filter { chosen.contains($0.id) }.map(\.ref) }
}
