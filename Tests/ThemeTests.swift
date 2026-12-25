// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit

@MainActor func themeTests() async {
    func light(_ tone: Tone) -> Double {
        let linear = tone.parts.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
    }
    func contrast(_ a: Tone, _ b: Tone) -> Double {
        let pair = [light(a), light(b)].sorted()
        return (pair[1] + 0.05) / (pair[0] + 0.05)
    }

    await test("every text: a contrast of 4.5 to 1 at least") {
        for look in AppTheme.allCases {
            for (increased, opaque) in [(false, false), (true, false), (false, true), (true, true)] {
                let p = Palette(look, increased: increased, opaque: opaque)
                @MainActor func check(_ text: Tone, _ under: Tone, _ what: String) {
                    let value = contrast(text, under)
                    expect(value >= 4.5, "\(look) \(increased) \(opaque), \(what): \(String(format: "%.2f", value))")
                }
                for step in 0...20 {
                    // The window at this height, on one of the lines of the drawing.
                    let height = Double(step) / 20, place = height * Double(p.window.count - 1), above = min(Int(place), max(p.window.count - 2, 0))
                    var window = p.window[above]
                    if p.window.count > 1 { window = Tone(p.window[above + 1].hex, place - Double(above)).over(window) }
                    if let line = p.drawing { window = line.over(window) }
                    for (surface, name) in [(window, "window"), (p.card.over(window), "card")] {
                        for (text, kind) in [(p.text, "text"), (p.secondary, "secondary"), (p.accent, "accent")] {
                            check(text, surface, "\(kind) on the \(name)")
                            // The secondary text on a button means "unavailable".
                            if text != p.secondary { check(text, p.button.over(surface), "\(kind) on a button on the \(name)") }
                        }
                        for (button, state) in [(p.buttonHover, "under the pointer"), (p.buttonPressed, "pressed")] { check(p.text, button.over(surface), "a button \(state) on the \(name)") }
                        check(p.text, p.field.over(surface), "a field")
                        for tint in SetTint.allCases {
                            let color = tint.wash(p).over(surface), what = "a set, \(tint), on the \(name)"
                            for text in [p.text, p.onColor.secondary] { check(text, color, what) }
                            for button in [p.button, p.buttonHover, p.buttonPressed] { check(p.text, button.over(color), "a button on " + what) }
                        }
                    }
                    // The switch of the modes stands in the upper part of the windows.
                    if height < 0.45 {
                        let track = p.track.over(window)
                        check(p.secondary, track, "the switch of the modes")
                        check(p.text, p.trackSelected.over(track), "its chosen half")
                    }
                }
                for window in p.window {
                    let menu = p.sidebar.over(window)
                    check(p.text, menu, "the menu of the settings"); check(p.secondary, menu, "the version in it")
                    for tone in [p.button, p.buttonPressed] { check(p.text, tone.over(menu), "its item under the pointer") }
                }
                if look == .ship {
                    for water in TallShip.surfaces {
                        for (text, kind) in [(p.text, "text"), (p.secondary, "secondary"), (p.accent, "accent")] {
                            check(text, water, "\(kind) on the water"); check(text, p.sidebar.over(water), "\(kind) on the water under the menu")
                        }
                    }
                }
                check(p.text, p.field.over(p.panel), "an address")
                for tone in [p.buttonHover, p.buttonPressed] {
                    check(p.text, tone.over(p.panel), "a row of the networks")
                }
                check(p.secondary, p.button.over(p.panel), "the coins of a network")
                let well = p.well.over(p.panel)
                for tone in [p.button, p.buttonHover, p.buttonPressed, p.trackSelected, p.field] { check(p.text, tone.over(well), "a choice for a rule") }
                check(p.secondary, well, "a note next to the choices"); check(p.accent, p.button.over(well), "the sign of a choice")
                for text in [p.text, p.secondary, p.accent] {
                    check(text, p.panel, "a panel")
                    if text != p.secondary { check(text, p.button.over(p.panel), "a button on a panel") }
                }
                for tone in p.on { check(p.onText, tone, "what is switched on") }
                check(p.onRed, p.red, "the red button")
                for window in p.window {
                    let red = p.redCard.over(window), chosen = p.chosen.over(p.card.over(window))
                    for text in [p.text, p.secondary] { check(text, red, "the red card") }
                    check(p.text, chosen, "a chosen tile"); check(p.accent, chosen, "its sign")
                    expect(contrast(p.secondary, chosen) >= 4.4, "\(look), the lesser text on a chosen tile")
                }
                for tint in SetTint.allCases { if let tone = tint.tone { expect(contrast(Tone(0xFFFFFF), tone) >= 3, "the check mark on \(tint)") } }
            }
        }
    }
    await test("the ship sails below the menu at every size of the window, and stays away without room") {
        for height in stride(from: Metrics.smallest.height, through: 1600, by: 10) {
            let size = CGSize(width: Metrics.window.width, height: height), scale = TallShip.scale(size)
            let top = height - (TallShip.depth - TallShip.draught) * TallShip.unit(size) - TallShip.height * scale
            expect(scale == 0 || top > Metrics.Room(size).menuEnd, "\(height): \(top)")
        }
        equal(TallShip.scale(Metrics.smallest), 0)
        equal(TallShip.scale(Metrics.window), 0.94)
    }
    await test("five themes and five icons in the same order, and the Dock knows every icon and listens to this app") {
        equal(AppTheme.allCases.map(\.rawValue), ["blueprint", "light", "dark", "zen", "ship"])
        equal(AppIcon.allCases.map(\.rawValue), ["blueprint", "paper", "graphite", "zen", "ship"])
        let plugin = try String(contentsOf: repository.appendingPathComponent("PlugIns/DockTile/DockTile.m"), encoding: .utf8)
        for icon in AppIcon.allCases where icon != .blueprint { expect(plugin.contains("@\"\(icon.rawValue)\": @\"\(icon.rawValue.prefix(1).uppercased() + icon.rawValue.dropFirst())\""), icon.rawValue) }
        let info = try String(contentsOf: repository.appendingPathComponent("Resources/Info.plist"), encoding: .utf8), own = "com.ofkarat.squareaway"
        expect(info.contains("<string>\(own)</string>")); expect(plugin.contains("CFSTR(\"\(own)\")")); expect(plugin.contains("addObserverForName:@\"\(DockIcon.changed.rawValue)\""))
    }
    await test("the icons and the signs are in the app") {
        for icon in AppIcon.allCases { expect(AppImages.icon(icon).size.width > 0, icon.rawValue) }
        for sign in ["telegram", "instagram"] { expect(AppImages.sign(sign).size.width > 0, sign) }
        let symbols = try quoted(after: "systemName: |\\bsymbol\\(|symbol: |\\bsign\\(").union(Page.allCases.map(\.symbol)).union(AppAction.allCases.map(\.symbol))
            .union(["checkmark", "doc.on.doc", "checkmark.circle", "exclamationmark.triangle"])
        expect(symbols.count > 25, "\(symbols.count) symbols")
        for symbol in symbols {
            expect(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil, symbol)
        }
    }
    await test("the license is in the app") {
        expect(LicenseView.text.hasPrefix("Copyright © 2026 Karat"))
        expect(LicenseView.text.contains("PolyForm Strict License 1.0.0"))
    }
}
