// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import SwiftUI

/// The picture of the "Tall Ship" theme along the lower edge of a window: the sea at night and a ship with all her sails
/// square to the wind. That is what sailors called "square away". It is the same every time and nothing in it moves.
struct TallShip: View {
    /// How bright the stars and the light on the horizon are.
    let strength: Double
    @Environment(\.layoutDirection) private var direction

    static let far = Tone(0x0C3E47), middle = Tone(0x08313A), near = Tone(0x05242C)
    static let hull = Tone(0x041A20), sail = Tone(0xEBDDB8), brass = Tone(0xF2BE62), light = Tone(0xF7CF7E)
    /// What a text may lie on. The tests work out the contrast.
    static let surfaces = [far, middle, near]

    var body: some View {
        Canvas { context, size in
            // The panel of the menu bar is covered with cards down to the lower edge, so there is only the sea.
            let isPicture = size.height < 120, isPanel = !isPicture && size.width < 520
            let unit = isPicture ? size.height / 150 : Self.unit(size)
            let water = size.height - (isPicture ? 34 : isPanel ? 30 : Self.depth) * unit
            let place = isPicture ? size.width * 0.66 : direction == .leftToRight ? 96 : size.width - 96
            if strength > 0 {
                stars(context, size, isPicture ? 0.5 : 1)
                if !isPanel { glow(context, CGPoint(x: place, y: water), 190 * unit) }
            }
            waves(context, size, level: water, height: 3.4 * unit, length: 46 * unit, shift: 0.2, Self.far)
            let scale = isPicture ? unit * 0.86 : isPanel ? 0 : Self.scale(size)
            if scale > 0 { ship(context, at: CGPoint(x: place, y: water + Self.draught * unit), scale: scale) }
            waves(context, size, level: water + 14 * unit, height: 4.6 * unit, length: 64 * unit, shift: 1.7, Self.middle)
            waves(context, size, level: water + 34 * unit, height: 5.6 * unit, length: 88 * unit, shift: 3.1, Self.near)
        }
        .drawingGroup()
        .accessibilityHidden(true)
    }

    /// The depth of the sea in the window and how deep the ship lies in it; everything becomes smaller with a low window.
    static let depth: CGFloat = 62, draught: CGFloat = 9, height: CGFloat = 151
    static func unit(_ size: CGSize) -> CGFloat { min(1, size.height / 660) }

    /// In the window the ship sails where there is nothing to read: under the menu. Without enough room there she stays away.
    static func scale(_ size: CGSize) -> CGFloat {
        let unit = unit(size), room = size.height - (depth - draught) * unit - Metrics.Room(size).menuEnd - 10
        let scale = min(0.94 * unit, room / height)
        return scale < 0.3 ? 0 : scale
    }

    private func stars(_ context: GraphicsContext, _ size: CGSize, _ scale: Double) {
        /// Place in the window, size in points, brightness. None of them stands where the title of a page may be.
        let all: [(x: Double, y: Double, size: Double, light: Double)] = [
            (0.40, 0.016, 1.8, 0.7), (0.52, 0.055, 1.4, 0.5), (0.74, 0.025, 2.0, 0.7), (0.93, 0.09, 1.6, 0.6), (0.985, 0.33, 1.4, 0.45),
            (0.035, 0.52, 1.6, 0.55), (0.16, 0.57, 1.3, 0.45), (0.09, 0.63, 1.8, 0.6), (0.985, 0.58, 1.4, 0.4), (0.62, 0.075, 1.3, 0.4),
        ]
        for star in all {
            let side = star.size * scale
            context.fill(Path(ellipseIn: CGRect(x: star.x * size.width, y: star.y * size.height, width: side, height: side)), with: .color(.white.opacity(star.light * strength)))
        }
    }

    /// The light behind the ship, just above the water.
    private func glow(_ context: GraphicsContext, _ place: CGPoint, _ reach: CGFloat) {
        var area = context
        area.translateBy(x: place.x, y: place.y)
        area.scaleBy(x: reach, y: reach * 0.5)
        let colors = [Self.light.color.opacity(0.2 * strength), Self.light.color.opacity(0.07 * strength), Self.light.color.opacity(0)]
        area.fill(Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)), with: .radialGradient(Gradient(colors: colors), center: .zero, startRadius: 0, endRadius: 1))
    }

    /// Low waves with sharp crests, like in an old engraving.
    private func waves(_ context: GraphicsContext, _ size: CGSize, level: CGFloat, height: CGFloat, length: CGFloat, shift: CGFloat, _ tone: Tone) {
        let line = Path { path in
            var x = -length * shift.truncatingRemainder(dividingBy: 1)
            path.move(to: CGPoint(x: x, y: level))
            while x < size.width {
                path.addQuadCurve(to: CGPoint(x: x + length, y: level), control: CGPoint(x: x + length * 0.42, y: level + height * 2))
                x += length
            }
        }
        var sea = line
        sea.addLine(to: CGPoint(x: size.width + length, y: size.height + 1))
        sea.addLine(to: CGPoint(x: -length, y: size.height + 1))
        sea.closeSubpath()
        context.fill(sea, with: .color(tone.color))
        context.stroke(line, with: .color(Self.sail.color.opacity(0.13 * strength)), lineWidth: 1)
    }

    /// The ship is drawn around the middle of her waterline.
    private func ship(_ context: GraphicsContext, at place: CGPoint, scale: CGFloat) {
        var ship = context
        ship.translateBy(x: place.x, y: place.y)
        ship.scaleBy(x: direction == .leftToRight ? scale : -scale, y: scale)
        let masts: [(x: CGFloat, top: CGFloat, sails: [CGFloat])] = [(-37, 122, [34, 29, 22]), (0, 146, [42, 35, 27]), (35, 128, [36, 30, 23])]
        // Ropes from the masts to the bow and to the stern.
        ship.stroke(Path { path in
            for (from, to) in [(CGPoint(x: 35, y: -126), CGPoint(x: 78, y: -36)), (CGPoint(x: 35, y: -96), CGPoint(x: 68, y: -32)), (CGPoint(x: -37, y: -120), CGPoint(x: -64, y: -30)),
                               (CGPoint(x: 0, y: -144), CGPoint(x: 35, y: -104)), (CGPoint(x: 0, y: -144), CGPoint(x: -37, y: -98))] {
                path.move(to: from)
                path.addLine(to: to)
            }
        }, with: .color(Self.sail.color.opacity(0.35)), lineWidth: 0.7)
        // Masts and the bowsprit.
        ship.stroke(Path { path in
            for mast in masts { path.move(to: CGPoint(x: mast.x, y: -18)); path.addLine(to: CGPoint(x: mast.x, y: -mast.top)) }
            path.move(to: CGPoint(x: 52, y: -24))
            path.addLine(to: CGPoint(x: 80, y: -37))
        }, with: .color(Self.hull.color), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        // The jibs between the first mast and the bow.
        ship.fill(Path { path in
            for (top, low, near) in [(CGPoint(x: 37, y: -112), CGPoint(x: 73, y: -38), CGPoint(x: 50, y: -46)), (CGPoint(x: 37, y: -84), CGPoint(x: 62, y: -33), CGPoint(x: 42, y: -36))] {
                path.move(to: top)
                path.addLine(to: low)
                path.addQuadCurve(to: near, control: CGPoint(x: (low.x + near.x) / 2, y: (low.y + near.y) / 2 + 3))
                path.closeSubpath()
            }
        }, with: .color(Self.sail.color.opacity(0.62)))
        for (number, mast) in masts.enumerated() {
            var y: CGFloat = -mast.top + 14
            for (row, width) in mast.sails.reversed().enumerated() {
                let height: CGFloat = [20, 26, 31][row]
                // One sail of brass, like the square of the icon that is just being put straight.
                sail(ship, x: mast.x, y: y, width: width, height: height, number == 1 && row == 1 ? Self.brass : Self.sail)
                y += height + 5
            }
        }
        // The hull with its light stripe, the ports and the lanterns.
        ship.fill(Path { path in
            path.move(to: CGPoint(x: -66, y: -34))
            path.addLine(to: CGPoint(x: -48, y: -32))
            path.addQuadCurve(to: CGPoint(x: 58, y: -27), control: CGPoint(x: 0, y: -14))
            path.addQuadCurve(to: CGPoint(x: 42, y: 4), control: CGPoint(x: 55, y: -8))
            path.addLine(to: CGPoint(x: -54, y: 4))
            path.addQuadCurve(to: CGPoint(x: -66, y: -34), control: CGPoint(x: -62, y: -12))
            path.closeSubpath()
        }, with: .color(Self.hull.color))
        ship.stroke(Path { path in
            path.move(to: CGPoint(x: -62, y: -22))
            path.addQuadCurve(to: CGPoint(x: 54, y: -17), control: CGPoint(x: 0, y: -5))
        }, with: .color(Self.sail.color.opacity(0.5)), lineWidth: 1.4)
        ship.fill(Path { path in
            for x in stride(from: CGFloat(-50), through: 40, by: 10) { path.addRect(CGRect(x: x, y: -14.6 + 0.0021 * (x - 2) * (2 - x) + 5, width: 3, height: 2.6)) }
        }, with: .color(Self.light.color.opacity(0.85)))
        ship.fill(Path { path in
            path.move(to: CGPoint(x: 0, y: -150))
            path.addQuadCurve(to: CGPoint(x: -15, y: -146), control: CGPoint(x: -8, y: -151))
            path.addLine(to: CGPoint(x: 0, y: -143))
            path.closeSubpath()
        }, with: .color(Self.brass.color))
    }

    /// A square sail filled with wind, under its yard.
    private func sail(_ context: GraphicsContext, x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat, _ tone: Tone) {
        let half = width / 2
        context.fill(Path { path in
            path.move(to: CGPoint(x: x - half * 0.92, y: y))
            path.addLine(to: CGPoint(x: x + half * 0.92, y: y))
            path.addQuadCurve(to: CGPoint(x: x + half, y: y + height), control: CGPoint(x: x + half * 0.93, y: y + height * 0.5))
            path.addQuadCurve(to: CGPoint(x: x - half, y: y + height), control: CGPoint(x: x, y: y + height * 0.84))
            path.addQuadCurve(to: CGPoint(x: x - half * 0.92, y: y), control: CGPoint(x: x - half * 0.93, y: y + height * 0.5))
            path.closeSubpath()
        }, with: .linearGradient(Gradient(colors: [tone.color, tone.color.opacity(0.8)]), startPoint: CGPoint(x: x, y: y), endPoint: CGPoint(x: x, y: y + height)))
        context.stroke(Path { path in
            path.move(to: CGPoint(x: x - half - 1.5, y: y - 0.6))
            path.addLine(to: CGPoint(x: x + half + 1.5, y: y - 0.6))
        }, with: .color(Self.hull.color), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
    }
}
