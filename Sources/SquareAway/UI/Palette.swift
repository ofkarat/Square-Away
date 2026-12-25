// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import SwiftUI

/// A color as numbers, so that the tests can work out the contrast.
struct Tone: Equatable {
    var hex: UInt32
    var alpha: Double

    init(_ hex: UInt32, _ alpha: Double = 1) {
        self.hex = hex
        self.alpha = alpha
    }

    var parts: [Double] { [Double(hex >> 16 & 255) / 255, Double(hex >> 8 & 255) / 255, Double(hex & 255) / 255] }
    var color: Color { Color(.sRGB, red: parts[0], green: parts[1], blue: parts[2], opacity: alpha) }
    var native: NSColor { NSColor(srgbRed: parts[0], green: parts[1], blue: parts[2], alpha: alpha) }

    /// This tone laid over an opaque one.
    func over(_ base: Tone) -> Tone {
        let mixed = zip(parts, base.parts).map { (own: Double, under: Double) -> UInt32 in
            let part: Double = own * alpha + under * (1 - alpha)
            return UInt32((part * 255).rounded())
        }
        return Tone(mixed[0] << 16 | mixed[1] << 8 | mixed[2])
    }
}

/// The colors of a theme. Every text is readable on what lies under it: at least 4.5:1.
struct Palette: Equatable {
    let look: AppTheme
    /// "Increase contrast" in the settings of macOS.
    let increased: Bool
    /// "Reduce transparency" in the settings of macOS.
    let opaque: Bool
    /// On the color of a set the lesser texts are stronger.
    private var isOnColor = false
    var onColor: Palette {
        var palette = self
        palette.isOnColor = true
        return palette
    }

    init(_ look: AppTheme, increased: Bool = false, opaque: Bool = false) {
        self.look = look
        self.increased = increased
        self.opaque = opaque
    }

    private func pick<T>(_ blueprint: T, _ light: T, _ dark: T, _ zen: T, _ ship: T) -> T {
        switch look {
        case .blueprint: return blueprint
        case .light: return light
        case .dark: return dark
        case .zen: return zen
        case .ship: return ship
        }
    }

    // MARK: Surfaces

    /// From top to bottom.
    var window: [Tone] {
        pick([Tone(0x0A1F3D), Tone(0x0F3564), Tone(0x113C6D)], [Tone(0xF7F9FC), Tone(0xEEF2F7)], [Tone(0x1C1C1E)], [Tone(0xF6F0E4), Tone(0xEADFCB)],
             [Tone(0x05202A), Tone(0x0A3640), Tone(0x0D434C)])
    }

    /// The lines of the drawing behind everything: squared paper, or sand combed with a rake.
    var drawing: Tone? { opaque ? nil : pick(Tone(0xFFFFFF, increased ? 0.025 : 0.05), nil, nil, Tone(0x6B5A38, increased ? 0.05 : 0.11), nil) }

    var card: Tone {
        pick(opaque ? Tone(0x1B4577) : Tone(0xFFFFFF, 0.07), Tone(0xFFFFFF), Tone(0x2A2A2D), opaque ? Tone(0xFBF7EE) : Tone(0xFFFDF8, 0.62), opaque ? Tone(0x15454E) : Tone(0xE9FFFA, 0.07))
    }
    var line: Tone {
        increased ? pick(Tone(0xFFFFFF, 0.6), Tone(0x000000, 0.5), Tone(0xFFFFFF, 0.55), Tone(0x3B2F18, 0.6), Tone(0xFFFFFF, 0.6))
                  : pick(Tone(0xFFFFFF, 0.13), Tone(0x0B2A55, 0.09), Tone(0xFFFFFF, 0.09), Tone(0x5B4A2A, 0.15), Tone(0xE9FFFA, 0.13))
    }
    /// The menu on the side, over the window.
    var sidebar: Tone { pick(Tone(0x000000, opaque ? 0 : 0.14), Tone(0x0B2A55, 0.03), Tone(0xFFFFFF, 0.03), Tone(0x6B5A38, 0.07), Tone(0x000000, opaque ? 0 : 0.12)) }
    /// Sheets, the bar with the buttons and the plate before closing.
    var panel: Tone { pick(Tone(0x12335C), Tone(0xFFFFFF), Tone(0x2A2A2D), Tone(0xFBF7EE), Tone(0x0E3B44)) }

    /// What cannot be taken back: the button, what is written on it, and the card it stands on.
    var red: Tone { Tone(0xD0342C) }
    var onRed: Tone { Tone(0xFFFFFF) }
    var redCard: Tone { opaque && look.isDark ? Tone(0xD0342C, 0.3).over(panel) : Tone(0xD0342C, look.isDark ? 0.3 : 0.1) }
    var redLine: Tone { look.isDark ? Tone(0xFF7F75, increased ? 0.9 : 0.45) : Tone(0xD0342C, increased ? 0.9 : 0.35) }
    /// Lies over the tile that is chosen. A line around it would look like the mark of a click that never goes away.
    var chosen: Tone { Tone(accent.hex, look.isDark ? 0.12 : 0.14) }

    // MARK: Texts

    var text: Tone { pick(Tone(0xFFFFFF), Tone(0x1B2330), Tone(0xF5F5F7), Tone(0x2B241A), Tone(0xFFFFFF)) }
    var secondary: Tone {
        increased || isOnColor ? pick(Tone(0xE6EFFB), Tone(0x343D49), Tone(0xD4D4DA), Tone(0x3F3525), Tone(0xE4F3F0)) : pick(Tone(0xD3E2F5), Tone(0x55606E), Tone(0xA9A9B0), Tone(0x5F523F), Tone(0xC6DEDC))
    }
    var accent: Tone { pick(Tone(0xC8F264), Tone(0x1A55AD), Tone(0xBDEB5E), Tone(0x2F5624), Tone(0xF7CF7E)) }

    // MARK: Controls

    /// What is switched on or chosen, from top to bottom, and what is written on it.
    var on: [Tone] {
        pick([Tone(0xD6F774), Tone(0x9FE23C)], [Tone(0x2B6FD9), Tone(0x1B55BC)], [Tone(0xCBF06C), Tone(0x93D63A)], [Tone(0x4F8038), Tone(0x3A6529)], [Tone(0xFBDD97), Tone(0xE3A848)])
    }
    var onFill: LinearGradient { LinearGradient(colors: on.colors, startPoint: .top, endPoint: .bottom) }
    var onText: Tone { pick(Tone(0x14260A), Tone(0xFFFFFF), Tone(0x16240A), Tone(0xFFFFFF), Tone(0x2A1B05)) }

    var field: Tone { pick(opaque ? Tone(0x0C2747) : Tone(0x061428, 0.42), Tone(0xEFF3F8), Tone(0x3A3A3E), Tone(0xFFFFFF, 0.75), opaque ? Tone(0x0A2D35) : Tone(0x02141A, 0.42)) }
    /// The place on a sheet where buttons lie: they stand out from it in every theme.
    var well: Tone { pick(field, Tone(0xF6F8FB), Tone(0x1F1F22), field, field) }
    var button: Tone { pick(opaque ? Tone(0x265389) : Tone(0xFFFFFF, 0.1), Tone(0xEAEFF6), Tone(0x3A3A3E), Tone(0x6B5A38, 0.11), opaque ? Tone(0x1E5661) : Tone(0xE9FFFA, 0.1)) }
    var buttonHover: Tone { pick(opaque ? Tone(0x2F5F98) : Tone(0xFFFFFF, 0.15), Tone(0xE0E7F0), Tone(0x434348), Tone(0x6B5A38, 0.17), opaque ? Tone(0x26636F) : Tone(0xE9FFFA, 0.15)) }
    var buttonPressed: Tone { pick(opaque ? Tone(0x1D4674) : Tone(0xFFFFFF, 0.05), Tone(0xD5DEE9), Tone(0x303034), Tone(0x6B5A38, 0.22), opaque ? Tone(0x184A54) : Tone(0xE9FFFA, 0.05)) }

    var track: Tone { pick(opaque ? Tone(0x0F3158) : Tone(0xFFFFFF, 0.08), Tone(0xE4E9F0), Tone(0x2F2F33), Tone(0x6B5A38, 0.13), opaque ? Tone(0x0C343D) : Tone(0xE9FFFA, 0.08)) }
    var trackSelected: Tone { pick(Tone(0x2F6FB3), Tone(0xFFFFFF), Tone(0x5A5A60), Tone(0xFFFFFF), Tone(0x2B7480)) }

    /// The switch that is off.
    var switchOff: Tone { pick(opaque ? Tone(0x3A669B) : Tone(0xFFFFFF, 0.18), Tone(0xCBD3DE), Tone(0x4A4A50), Tone(0x6B5A38, 0.26), opaque ? Tone(0x34707B) : Tone(0xE9FFFA, 0.18)) }
}

extension Array where Element == Tone {
    var colors: [Color] { map(\.color) }
}

private struct PaletteKey: EnvironmentKey {
    static let defaultValue = Palette(.blueprint)
}

extension EnvironmentValues {
    var palette: Palette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}
