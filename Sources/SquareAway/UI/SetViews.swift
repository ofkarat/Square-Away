// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import SwiftUI

extension SetTint {
    /// Nil: the color of the theme.
    var tone: Tone? {
        switch self {
        case .theme: return nil
        case .red: return Tone(0xD9453D)
        case .orange: return Tone(0xCC6A12)
        case .yellow: return Tone(0xB98A06)
        case .green: return Tone(0x2F9150)
        case .teal: return Tone(0x148C95)
        case .blue: return Tone(0x2E77E5)
        case .purple: return Tone(0x8A58E0)
        case .pink: return Tone(0xD44A86)
        case .gray: return Tone(0x6E7886)
        }
    }

    func color(_ palette: Palette) -> Color { (tone ?? palette.accent).color }
    func fill(_ palette: Palette) -> AnyShapeStyle { tone.map { AnyShapeStyle($0.color.gradient) } ?? AnyShapeStyle(palette.onFill) }
    /// What is written on it.
    func ink(_ palette: Palette) -> Color { tone == nil ? palette.onText.color : .white }
    /// The background of a whole set: thin enough for what is written there.
    func wash(_ palette: Palette) -> Tone { Tone((tone ?? palette.accent).hex, palette.look.isDark ? tone == nil ? 0.1 : 0.26 : 0.18) }
}

/// The sign of a set on its color.
struct SetBadge: View {
    let look: SetLook
    let side: CGFloat
    @Environment(\.palette) private var palette

    var body: some View {
        Image(systemName: look.symbol)
            .font(.system(size: side * 0.44, weight: .medium))
            .foregroundStyle(look.tint.ink(palette))
            .frame(width: side, height: side)
            .background(look.tint.fill(palette), in: RoundedRectangle(cornerRadius: side * 0.28, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// The surface of a set: its background and its frame.
struct SetSurface: ViewModifier {
    let look: SetLook
    var radius: CGFloat = 16
    var hasFrame: Bool?
    var hasFill: Bool?
    /// Without a color of its own.
    var isBare = false
    @Environment(\.palette) private var palette

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous), isFramed = hasFrame ?? look.hasFrame, isFilled = hasFill ?? look.hasFill
        content
            .environment(\.palette, isFilled ? palette.onColor : palette)
            .background { if isFilled { shape.fill(look.tint.wash(palette).color) } }
            .background { if !isBare { shape.fill(palette.card.color) } }
            .overlay { if isFramed { shape.strokeBorder(look.tint.color(palette), lineWidth: 1.8) } else if !isBare { shape.strokeBorder(palette.line.color, lineWidth: 1) } }
    }
}

/// The files and the pages of a set as small labels.
struct SetLabels: View {
    let set: AppSet
    @Environment(\.palette) private var palette

    var body: some View {
        Flow(gap: 6) {
            ForEach(set.files) { file in label(file.name) { ProgramIcon(image: file.icon, side: Metrics.labelSign) }.opacity(file.url == nil ? 0.5 : 1) }
            ForEach(set.pages) { page in label(page.title) { Image(systemName: "globe").font(.system(size: 10.5, weight: .medium)).foregroundStyle(palette.accent.color) } }
        }
        .accessibilityElement(children: .combine)
    }

    private func label<Sign: View>(_ text: String, @ViewBuilder _ sign: () -> Sign) -> some View {
        HStack(spacing: 5) {
            sign()
            Text(verbatim: text).font(.system(size: 12, weight: .medium)).lineLimit(1).truncationMode(.middle).frame(maxWidth: Metrics.labelText, alignment: .leading).fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 9)
        .frame(height: Metrics.label)
        .background(palette.button.color, in: Capsule())
    }
}

/// The keys of a set or a command, as they are written on the keyboard.
struct KeyLabel: View {
    let keys: KeyCombo
    @Environment(\.palette) private var palette

    var body: some View {
        Text(verbatim: keys.text)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(palette.secondary.color)
            .padding(.horizontal, 7)
            .frame(height: Metrics.label)
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(palette.line.color, lineWidth: 1))
    }
}

/// The address of a page and the browser it is for.
struct PageField: View {
    @Binding var address: String
    @Binding var browser: String?
    /// Nil: the field stands for one page, and there is nothing to press.
    var add: (() -> Void)?
    @UIState private var browsers: [Browsers.Browser] = []
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                NameField(label: L("Address of the page"), hint: "youtube.com", text: $address, isFirst: false, height: Metrics.field.height)
                    .environment(\.layoutDirection, .leftToRight)
                    .onSubmit { if PageRef.url(address) != nil { add?() } }
                PopUp(label: L("Browser"), choices: [(String?.none, L("Same as the system"))] + browsers.map { ($0.id, $0.name) }, selection: $browser).frame(width: add == nil ? Metrics.browser : Metrics.field.width)
                if let add { PushButton(push: Push(title: L("Add"), isReady: PageRef.url(address) != nil, action: add)).frame(width: Metrics.add) }
            }
            Steady(notes[Browsers.canClose(browser) ? 0 : 1], others: notes)
                .font(.system(size: 11.5))
                .foregroundStyle(palette.secondary.color)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onAppear { browsers = Browsers.all() }
    }

    private var notes: [String] {
        [L("Opening needs no permission. Before closing a tab macOS asks once whether I may control the browser."), L("This browser opens pages, but does not let others close them.")]
    }
}
