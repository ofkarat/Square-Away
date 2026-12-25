// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit
import SwiftUI

/// The macOS 27 SDK turns "@State" into a macro whose plugin ships only with Xcode; the classic
/// property wrapper is still there, reachable through this alias (works with Command Line Tools).
typealias UIState = SwiftUI.State

/// Gives a window its theme, language and direction, and changes them on the fly.
struct Themed<Content: View>: View {
    @ObservedObject var settings: Settings
    @ViewBuilder var content: () -> Content
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let theme = settings.shownTheme
        let palette = Palette(theme, increased: contrast == .increased, opaque: reduceTransparency)
        content()
            .environment(\.palette, palette)
            .environment(\.colorScheme, theme.isDark ? .dark : .light)
            .environment(\.locale, Loc.locale)
            .environment(\.layoutDirection, Loc.isRightToLeft ? .rightToLeft : .leftToRight)
            .foregroundStyle(palette.text.color)
            .tint(palette.accent.color)
            // Neither do the rings of macOS stay around what was pressed last.
            .focusEffectDisabled()
            .background(WindowLook(isDark: theme.isDark))
    }
}

/// The parts macOS draws itself (the title bar, menus, selected text) follow the theme. The app as a whole keeps
/// the look of the system: that is how it knows when the system changes it.
private struct WindowLook: NSViewRepresentable {
    let isDark: Bool

    func makeNSView(context: Context) -> Carrier { Carrier() }
    func updateNSView(_ view: Carrier, context: Context) { view.isDark = isDark }

    final class Carrier: NSView {
        var isDark = true { didSet { apply() } }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); apply() }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        private func apply() {
            let name: NSAppearance.Name = isDark ? .darkAqua : .aqua
            if let window, window.appearance?.name != name { window.appearance = NSAppearance(named: name) }
        }
    }
}

/// The background of the window: a plain color, squared paper, sand combed with a rake, or the sea with a ship.
/// It never moves, so it is drawn once.
struct ThemeBackground: View {
    @Environment(\.palette) private var palette

    var body: some View {
        ZStack {
            LinearGradient(colors: palette.window.colors, startPoint: .top, endPoint: .bottom)
            if let tone = palette.drawing { Drawing(look: palette.look, tone: tone) }
            if palette.look == .ship { TallShip(strength: palette.opaque ? 0 : palette.increased ? 0.5 : 1) }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private struct Drawing: View {
        let look: AppTheme
        let tone: Tone

        var body: some View {
            Canvas { context, size in
                if look == .zen { sand(context, size) } else { paper(context, size) }
            }
            .drawingGroup()
        }

        /// Thin lines, every fifth one a little stronger.
        private func paper(_ context: GraphicsContext, _ size: CGSize) {
            let step: CGFloat = 24
            for (isStrong, share) in [(false, 0.6), (true, 1.0)] {
                var lines = Path()
                for number in 0...Int(max(size.width, size.height) / step) where (number % 5 == 0) == isStrong {
                    let place = CGFloat(number) * step + 0.5
                    if place < size.width { lines.move(to: CGPoint(x: place, y: 0)); lines.addLine(to: CGPoint(x: place, y: size.height)) }
                    if place < size.height { lines.move(to: CGPoint(x: 0, y: place)); lines.addLine(to: CGPoint(x: size.width, y: place)) }
                }
                context.stroke(lines, with: .color(tone.color.opacity(share)), lineWidth: 1)
            }
        }

        /// Rings around two stones.
        private func sand(_ context: GraphicsContext, _ size: CGSize) {
            for (x, y, rings) in [(0.86, 0.16, 26), (0.12, 0.92, 22)] {
                var lines = Path()
                for ring in 3..<rings {
                    let radius = CGFloat(ring) * 13
                    lines.addEllipse(in: CGRect(x: size.width * x - radius * 1.25, y: size.height * y - radius, width: radius * 2.5, height: radius * 2))
                }
                context.stroke(lines, with: .color(tone.color), lineWidth: 1.5)
            }
        }
    }
}

// MARK: - Images

@MainActor
enum AppImages {
    private static var icons: [AppIcon: NSImage] = [:]

    /// The chosen icon of the app, as it stands in the Dock.
    static func icon(_ icon: AppIcon) -> NSImage {
        if let ready = icons[icon] { return ready }
        let image = Loc.resources.url(forResource: icon.fileName, withExtension: "png", subdirectory: "Icons").flatMap(NSImage.init(contentsOf:)) ?? NSImage()
        image.size = CGSize(width: Metrics.dockIcon, height: Metrics.dockIcon)
        icons[icon] = image
        return image
    }

    /// Nothing is open: the large pictures can be read again when they are needed.
    static func forget() { icons = [:] }

    /// Signs that Apple's symbols do not have: Telegram and Instagram (Simple Icons).
    static func sign(_ name: String) -> NSImage {
        if let ready = signs[name] { return ready }
        let image = Loc.resources.url(forResource: name, withExtension: "svg", subdirectory: "ThirdParty").flatMap(NSImage.init(contentsOf:)) ?? NSImage()
        image.isTemplate = true
        signs[name] = image
        return image
    }
    private static var signs: [String: NSImage] = [:]

    /// The logo as a monochrome template: three squares in line, and one that has yet to be put straight.
    static func squares(height: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: height, height: height), flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let side = height * 0.4, gap = height * 0.12, start = (height - 2 * side - gap) / 2
            context.setFillColor(.black)
            for (column, row) in [(0, 0), (0, 1), (1, 1)] {
                let place = CGRect(x: start + CGFloat(column) * (side + gap), y: start + CGFloat(row) * (side + gap), width: side, height: side)
                context.addPath(CGPath(roundedRect: place, cornerWidth: side * 0.24, cornerHeight: side * 0.24, transform: nil))
            }
            context.fillPath()
            context.translateBy(x: start + side * 1.5 + gap, y: start + side / 2)
            context.rotate(by: 0.3)
            context.addPath(CGPath(roundedRect: CGRect(x: -side * 0.46, y: -side * 0.46, width: side * 0.92, height: side * 0.92), cornerWidth: side * 0.22, cornerHeight: side * 0.22, transform: nil))
            context.fillPath()
            return true
        }
        image.isTemplate = true
        return image
    }
}

extension AppIcon {
    var fileName: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }

    var title: String {
        switch self {
        case .blueprint: return L("Blueprint")
        case .paper: return L("Paper")
        case .graphite: return L("Graphite")
        case .zen: return L("Zen")
        case .ship: return L("Tall Ship")
        }
    }
}

extension AppTheme {
    var title: String {
        switch self {
        case .blueprint: return L("Blueprint")
        case .light: return L("Light")
        case .dark: return L("Dark")
        case .zen: return L("Zen")
        case .ship: return L("Tall Ship")
        }
    }
}

/// The app icon without the empty margin around it, so that its visible square has the given side.
struct AppIconView: View {
    let icon: AppIcon
    let side: CGFloat

    var body: some View {
        let whole = side * 1024 / 824
        Image(nsImage: AppImages.icon(icon))
            .resizable()
            .interpolation(.high)
            .frame(width: whole, height: whole)
            .frame(width: side, height: side)
            .accessibilityHidden(true)
    }
}
