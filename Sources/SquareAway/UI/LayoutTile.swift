// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import SwiftUI

/// A small display with windows as they stand in a layout.
struct LayoutTile: View {
    let layout: WindowLayout
    let isChosen: Bool
    let height: CGFloat
    /// The lines for the name under the picture. Nil: the name is in the tooltip.
    var lines: Int?
    let action: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                picture
                if let lines { Text(verbatim: layout.title).font(.system(size: 12, weight: isChosen ? .semibold : .medium)).multilineTextAlignment(.center).lineLimit(lines, reservesSpace: true).minimumScaleFactor(0.7) }
            }
            .padding(lines == nil ? 4 : 6)
        }
        .buttonStyle(Style(isChosen: isChosen))
        .help(lines == nil ? layout.title : "")
        .accessibilityLabel(Text(verbatim: layout.title))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private var picture: some View {
        GeometryReader { area in
            let places = Self.places(layout, area.size)
            // The last ones first: the window in front lies on top and is the brightest.
            ForEach(Array(places.enumerated()).reversed(), id: \.offset) { number, place in
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .fill(isChosen ? AnyShapeStyle(palette.onFill) : AnyShapeStyle(palette.secondary.color.opacity(0.75)))
                    .opacity(Self.pairs.contains(layout) && number > 0 ? 0.45 : 1)
                    .overlay(RoundedRectangle(cornerRadius: 2.5, style: .continuous).strokeBorder(palette.panel.color.opacity(0.7), lineWidth: 1))
                    .frame(width: place.width, height: place.height)
                    .position(x: place.midX, y: place.midY)
            }
        }
        // About as wide as a display.
        .frame(maxWidth: height * 1.6)
        .frame(height: height)
        .background(palette.field.color, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        // Left is left in every language.
        .environment(\.layoutDirection, .leftToRight)
    }

    /// Here it matters which window is in front.
    private static let pairs: Set<WindowLayout> = [.leftRight, .rightLeft, .topBottom, .bottomTop, .corners]

    private static func places(_ layout: WindowLayout, _ size: CGSize) -> [CGRect] {
        let margin: CGFloat = size.height < 40 ? 4 : 6
        let room = CGRect(origin: .zero, size: size).insetBy(dx: margin, dy: margin)
        func slim(_ count: Int) -> [CGRect] { layout.frames(count, in: room, size: .init(), gap: 0).map { $0.insetBy(dx: 0.8, dy: 0.8) } }
        switch layout {
        case .center: return [room.insetBy(dx: room.width * 0.13, dy: room.height * 0.12)]
        case .fill: return [room]
        case .left, .right, .top, .bottom, .topLeft, .topRight, .bottomLeft, .bottomRight: return slim(1)
        case .leftRight, .rightLeft, .topBottom, .bottomTop: return slim(2)
        case .corners: return slim(4)
        case .columns: return slim(3)
        // Four windows in three quarters: that is not "Corners".
        case .grid: return WindowLayout.columns.frames(3, in: CGRect(x: room.minX, y: room.minY, width: room.width, height: room.height / 2), size: .init(), gap: 0).flatMap { [$0, $0.offsetBy(dx: 0, dy: room.height / 2)] }.map { $0.insetBy(dx: 0.8, dy: 0.8) }
        case .cascade:
            return (0..<3).reversed().map { index in
                let step = CGFloat(index)
                return CGRect(x: room.minX + step * room.width * 0.2, y: room.minY + step * room.height * 0.2, width: room.width * 0.6, height: room.height * 0.6)
            }
        }
    }

    private struct Style: ButtonStyle {
        let isChosen: Bool
        func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, isChosen: isChosen) }
    }

    private struct Face: View {
        let configuration: ButtonStyleConfiguration
        let isChosen: Bool
        @Environment(\.palette) private var palette
        @Environment(\.isEnabled) private var isEnabled
        @UIState private var isHovered = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
            configuration.label
                .foregroundStyle((isChosen ? palette.accent : isHovered ? palette.text : palette.secondary).color)
                .frame(maxWidth: .infinity)
                .background { if isChosen { shape.fill(palette.chosen.color) } else if isHovered { shape.fill(palette.button.color) } }
                .opacity(configuration.isPressed || !isEnabled ? 0.65 : 1)
                .contentShape(shape)
                .onHover { isHovered = $0 }
        }
    }
}

extension WindowLayout {
    var title: String {
        switch self {
        case .center: return L("Center")
        case .fill: return L("Fill")
        case .left: return L("Left")
        case .right: return L("Right")
        case .top: return L("Top")
        case .bottom: return L("Bottom")
        case .topLeft: return L("Top left")
        case .topRight: return L("Top right")
        case .bottomLeft: return L("Bottom left")
        case .bottomRight: return L("Bottom right")
        case .leftRight: return L("Left and right")
        case .rightLeft: return L("Right and left")
        case .topBottom: return L("Top and bottom")
        case .bottomTop: return L("Bottom and top")
        case .corners: return L("Corners")
        case .columns: return L("Columns")
        case .grid: return L("Grid")
        case .cascade: return L("Cascade")
        }
    }
}

/// The layouts side by side, five in a row.
struct LayoutTiles: View {
    let layouts: [WindowLayout]
    var height = Metrics.layout
    var isNamed = true
    let isChosen: (WindowLayout) -> Bool
    let action: (WindowLayout) -> Void
    @UIState private var width: CGFloat = 0

    private static let gap: CGFloat = 6

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Self.gap), count: Metrics.layoutsInRow), spacing: Self.gap) {
            ForEach(layouts, id: \.self) { layout in
                LayoutTile(layout: layout, isChosen: isChosen(layout), height: height, lines: isNamed ? lines : nil) { action(layout) }
            }
        }
        .background(GeometryReader { area in Color.clear.onChange(of: area.size.width, initial: true) { width = area.size.width } })
    }

    /// Where one name needs a second line all of them get it, so that the pictures stay in line.
    private var lines: Int {
        let room = (width + Self.gap) / CGFloat(Metrics.layoutsInRow) - Self.gap - 12, font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        return room > 0 && layouts.contains { ($0.title as NSString).size(withAttributes: [.font: font]).width * 0.85 > room } ? 2 : 1
    }
}
