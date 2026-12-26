// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import SwiftUI

/// The displays in small, with the open windows as they will stand after the button is pressed.
struct ScenePreview: View {
    let scene: WindowKeeper.Scene
    let options: WindowKeeper.Options
    let icon: (String) -> NSImage
    @Environment(\.palette) private var palette
    @Environment(\.layoutDirection) private var direction
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Windows that stand at the same place are one rectangle with several icons.
    private struct Group: Identifiable { let id: Int; let place: CGRect; let apps: [String] }

    var body: some View {
        GeometryReader { area in
            let displays = scene.displays.prefix(3).map(\.area), gap: CGFloat = 16
            let widths = displays.reduce(0) { $0 + $1.frame.width }, tallest = displays.map(\.frame.height).max() ?? 1
            let scale = displays.isEmpty ? 0.1 : min((area.size.width - gap * CGFloat(displays.count - 1)) / widths, area.size.height / tallest)
            HStack(alignment: .bottom, spacing: gap) {
                ForEach(Array(displays.enumerated()), id: \.offset) { number, display in picture(display, number, scale) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(height: Metrics.scene)
        // Left is left in every language.
        .environment(\.layoutDirection, .leftToRight)
        .animation(reduceMotion ? nil : .spring(duration: 0.35, bounce: 0.18), value: options.layout)
        .animation(reduceMotion ? nil : .spring(duration: 0.35, bounce: 0.18), value: options.own)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: options.size)
        .accessibilityHidden(true)
    }

    private func groups(_ display: WorkArea, _ number: Int) -> [Group] {
        let windows = scene.windows.filter { (options.takesFullScreen || !$0.isWhole) && options.display($0.app, now: $0.display, scene.displays) == number }
        // Nothing is open: three empty windows show the layout all the same.
        let count = windows.isEmpty ? 3 : windows.count
        let places = options.places(windows.isEmpty ? Array(repeating: "", count: count) : windows.map(\.app), in: display.free)
        var result: [Group] = []
        for (index, place) in places.enumerated() {
            // A window that is not touched is shown where it is.
            let place = place ?? windows[index].frame
            let app = windows.isEmpty ? [] : [windows[index].app]
            if let same = result.firstIndex(where: { $0.place == place }) { result[same] = Group(id: result[same].id, place: place, apps: result[same].apps + app) } else { result.append(Group(id: index, place: place, apps: app)) }
        }
        return result
    }

    private func picture(_ display: WorkArea, _ number: Int, _ scale: CGFloat) -> some View {
        let size = CGSize(width: display.frame.width * scale, height: display.frame.height * scale)
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let dock = (display.frame.maxY - display.free.maxY) * scale
        return ZStack(alignment: .topLeading) {
            shape.fill(palette.field.color)
            palette.line.color.frame(height: max(3, (display.free.minY - display.frame.minY) * scale))
            if dock > 4 {
                RoundedRectangle(cornerRadius: 3, style: .continuous).fill(palette.line.color)
                    .frame(width: size.width * 0.52, height: dock * 0.6)
                    .position(x: size.width / 2, y: size.height - dock * 0.45)
            }
            // The front window is drawn last.
            ForEach(groups(display, number).reversed()) { window($0, display, scale) }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(shape)
        .overlay(shape.strokeBorder(palette.line.color, lineWidth: 1))
    }

    private func window(_ group: Group, _ display: WorkArea, _ scale: CGFloat) -> some View {
        let width = group.place.width * scale, height = group.place.height * scale, bar = min(10, height * 0.16)
        let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
        return ZStack {
            shape.fill(palette.panel.color)
            shape.fill(palette.button.color)
            VStack(spacing: 0) {
                HStack(spacing: bar * 0.3) {
                    ForEach(0..<3, id: \.self) { _ in Circle().frame(width: bar * 0.38, height: bar * 0.38) }
                    Spacer(minLength: 0)
                }
                .environment(\.layoutDirection, direction)
                .foregroundStyle(palette.secondary.color.opacity(0.8))
                .padding(.horizontal, bar * 0.5)
                .frame(height: bar)
                icons(group.apps, CGSize(width: width, height: height - bar)).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .overlay(shape.strokeBorder(palette.accent.color.opacity(0.85), lineWidth: 1.2))
        .frame(width: width, height: height)
        .position(x: (group.place.midX - display.frame.minX) * scale, y: (group.place.midY - display.frame.minY) * scale)
    }

    @ViewBuilder private func icons(_ apps: [String], _ room: CGSize) -> some View {
        let shown = Array(apps.prefix(7)), side = min(30, room.height * 0.62, max(8, (room.width - 8) / CGFloat(max(1, shown.count)) - 4))
        HStack(spacing: 4) {
            ForEach(Array(shown.enumerated()), id: \.offset) { _, app in ProgramIcon(image: icon(app), side: side) }
            if apps.count > shown.count { Text(verbatim: "+\(apps.count - shown.count)").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(palette.secondary.color).fixedSize() }
        }
    }
}
