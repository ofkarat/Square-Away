// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit
import SwiftUI

/// How Square Away gets to the windows of other programs, as long as it cannot reach them.
struct AccessCard: View {
    @ObservedObject var windows: WindowKeeper
    let showsFullAccess: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Card(padding: 16) {
            HStack(alignment: .top, spacing: 14) {
                ProgramIcon(image: NSWorkspace.shared.icon(forFile: "/System/Applications/Shortcuts.app"), side: Metrics.programIcon)
                VStack(alignment: .leading, spacing: 5) {
                    Steady(titles[step], others: titles).font(.system(size: 14.5, weight: .semibold)).accessibilityAddTraits(.isHeader)
                    Steady(texts[step], others: texts).font(.system(size: 13)).foregroundStyle(palette.secondary.color).lineSpacing(2)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            ButtonRow(buttons: [
                isWaiting ? Push(title: L("Cancel"), action: windows.stopAdding) : Push(title: L("Full access…"), action: showsFullAccess),
                Push(title: windows.helper == .failed ? L("Try Again") : L("Add the shortcut"), isMain: true, isReady: !isWaiting) { windows.addShortcut() },
            ])
            .padding(.top, 14)
        }
    }

    private var isWaiting: Bool { step == 1 || step == 2 }

    private var step: Int {
        switch windows.helper {
        case .idle: return 0
        case .preparing: return 1
        case .waiting: return 2
        case .failed: return 3
        }
    }

    private var titles: [String] {
        [L("Apple's own app will move the windows"), L("One moment…"), L("Press the blue button in the window of %@", WindowShortcut.app), L("macOS could not prepare the shortcut")]
    }

    private var texts: [String] {
        let wait = L("Once is enough. I will notice by myself.")
        return [L("Add one ready-made shortcut to %@, and I can arrange the windows of all apps at once. No warnings, and no permission for every app.", WindowShortcut.app), wait, wait, L("It usually helps to sign in to iCloud in System Settings. Or give me full access.")]
    }
}

/// The permission for everything: what it gives, why macOS sounds so stern, and where to press.
struct FullAccessSheet: View {
    @ObservedObject var settings: Settings
    let close: () -> Void
    @UIState private var isDone = WindowRights.isFull
    @Environment(\.palette) private var palette

    var body: some View {
        SheetFace(title: L("Full access")) {
            Text(verbatim: L("With it windows move at once, minimized and full-screen ones too. Everything else works without it."))
                .font(.system(size: 13))
                .foregroundStyle(palette.secondary.color)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 12) {
                if WindowRights.isDivided {
                    step(1, L("Press + and choose Square Away.")) { PlusPicture(icon: settings.icon) }
                    step(2, L("Press the button on the left, the one for everything. macOS will name every danger: agree to each and confirm with your password.")) { ButtonsPicture(icon: settings.icon) }
                } else {
                    step(1, L("Turn on the switch next to Square Away.")) { SwitchPicture(icon: settings.icon) }
                }
            }
            .padding(.top, 16)
            VStack(alignment: .leading, spacing: 9) {
                Point(L("Why does macOS sound so stern?"), L("It says the same about every app that moves windows, whatever it really does."))
                Point(L("Does the developer see your Mac?"), L("No. Neither the files nor the screen. The app works only here, on your Mac."))
            }
            .lineSpacing(2)
            .padding(.top, 16)
            SheetBar(buttons: [
                Push(title: L("Later"), shortcut: .cancelAction, action: close),
                Push(title: isDone ? L("Done") : L("Open Settings"), isMain: true, shortcut: .defaultAction) { if isDone { close() } else { WindowRights.request() } },
            ], others: [L("Done"), L("Open Settings")])
        }
        .task {
            // macOS does not tell when the permission is given.
            while !Task.isCancelled, !isDone {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                isDone = WindowRights.isFull
            }
        }
    }

    private func step<Picture: View>(_ number: Int, _ text: String, @ViewBuilder _ picture: () -> Picture) -> some View {
        HStack(spacing: 14) {
            picture()
                .frame(width: Metrics.guide.width, height: Metrics.guide.height)
                .background(palette.field.color, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(palette.line.color, lineWidth: 1))
                // The windows of macOS are drawn as they are, from left to right.
                .environment(\.layoutDirection, .leftToRight)
                .accessibilityHidden(true)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: "\(number).").font(.system(size: 13, weight: .bold)).foregroundStyle(palette.accent.color).monospacedDigit()
                Text(verbatim: text).font(.system(size: 13)).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Pictures

/// A grey line in place of a text.
private struct Words: View {
    let width: CGFloat
    var height: CGFloat = 4
    @Environment(\.palette) private var palette
    var body: some View { Capsule().fill(palette.secondary.color.opacity(0.4)).frame(width: width, height: height) }
}

/// Shows where to press.
private struct Target: ViewModifier {
    var radius: CGFloat = 5
    @Environment(\.palette) private var palette
    func body(content: Content) -> some View { content.overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(palette.accent.color, lineWidth: 2).padding(-4)) }
}

/// The list in System Settings with the plus under it.
private struct PlusPicture: View {
    let icon: AppIcon
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<2, id: \.self) { row in
                HStack(spacing: 6) { RoundedRectangle(cornerRadius: 3).fill(palette.secondary.color.opacity(0.35)).frame(width: 11, height: 11); Words(width: row == 0 ? 52 : 40) }.frame(height: 19)
            }
            HStack(spacing: 8) {
                Text(verbatim: "+").font(.system(size: 14, weight: .semibold)).frame(width: 14, height: 14).modifier(Target())
                HStack(spacing: 5) { AppIconView(icon: icon, side: 13); Text(verbatim: "Square Away").font(.system(size: 10, weight: .semibold)).fixedSize() }
                    .padding(.horizontal, 7)
                    .frame(height: 20)
                    .background(palette.trackSelected.color, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            }
            .padding(.top, 5)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 16)
    }
}

/// The window with the three buttons.
private struct ButtonsPicture: View {
    let icon: AppIcon
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 5) {
            AppIconView(icon: icon, side: 18)
            Words(width: 70)
            Words(width: 96, height: 3)
            HStack(spacing: 6) {
                button(44, isMain: true).modifier(Target())
                Spacer(minLength: 0)
                button(24).opacity(0.45)
                button(44).opacity(0.45)
            }
            .padding(.top, 5)
        }
        .padding(.horizontal, 14)
    }

    private func button(_ width: CGFloat, isMain: Bool = false) -> some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous).fill(palette.buttonHover.color).frame(width: width, height: 15).overlay { if isMain { Words(width: width - 14, height: 3) } }
    }
}

/// The switch of older versions of macOS.
private struct SwitchPicture: View {
    let icon: AppIcon
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 7) {
            AppIconView(icon: icon, side: 18)
            Text(verbatim: "Square Away").font(.system(size: 11, weight: .semibold)).fixedSize()
            Spacer(minLength: 0)
            Capsule().fill(palette.onFill).frame(width: 26, height: 15).overlay(alignment: .trailing) { Circle().fill(.white).padding(2) }.modifier(Target(radius: 11))
        }
        .padding(.horizontal, 12)
    }
}
