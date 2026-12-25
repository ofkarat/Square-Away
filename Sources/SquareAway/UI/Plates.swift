// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit
import SwiftUI

/// Small plates in the corner of the screen: the question before programs are closed, and the report when something long is done.
/// They never take the keyboard focus.
@MainActor
final class Plates {
    enum Slot { case question, report }

    private let settings: Settings
    private var panels: [Slot: NSPanel] = [:]
    private var end: Task<Void, Never>?

    init(settings: Settings) { self.settings = settings }

    var isShown: Bool { !panels.isEmpty }

    /// The app has just left the Dock, and macOS has put everything of it away.
    func stay() { panels.values.forEach { $0.orderFrontRegardless() } }

    func hide(_ slot: Slot) {
        panels.removeValue(forKey: slot)?.orderOut(nil)
        if slot == .report { end?.cancel() }
    }

    /// "seconds": the plate leaves by itself.
    func show<Content: View>(_ slot: Slot, for seconds: Double? = nil, _ content: Content) {
        hide(slot)
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let panel = QuietPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.title = "Square Away"
        let view = FirstClickHostingView(rootView: Themed(settings: settings) { content })
        panel.contentView = view
        panel.setContentSize(view.fittingSize)
        let area = screen.visibleFrame
        // The report stands under the question.
        let top = slot == .report ? panels[.question].map { $0.frame.minY - Metrics.plateGap } ?? area.maxY - Metrics.plateEdge : area.maxY - Metrics.plateEdge
        panel.setFrameOrigin(NSPoint(x: Loc.isRightToLeft ? area.minX + Metrics.plateEdge : area.maxX - panel.frame.width - Metrics.plateEdge, y: top - panel.frame.height))
        // A report that is there already moves under the question.
        if slot == .question, let report = panels[.report] { report.setFrameTopLeftPoint(NSPoint(x: report.frame.minX, y: panel.frame.minY - Metrics.plateGap)) }
        panel.orderFrontRegardless()
        panels[slot] = panel
        guard let seconds else { return }
        end = Task {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9))
            if !Task.isCancelled { hide(slot) }
        }
    }
}

private final class QuietPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// The buttons work with the first click, although the panel never becomes key.
private final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// What all plates have in common.
private struct PlateFace<Content: View>: View {
    /// As wide as its only line.
    var isLine = false
    @ViewBuilder let content: () -> Content
    @Environment(\.palette) private var palette

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        VStack(alignment: .leading, spacing: 11, content: content)
            .padding(15)
            .frame(width: isLine ? nil : Metrics.plate)
            .background(palette.panel.color, in: shape)
            .overlay(shape.strokeBorder(palette.line.color, lineWidth: 1))
    }
}

/// The squares, a title and a text.
private struct PlateText: View {
    let title: String
    let text: String?
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(nsImage: AppImages.squares(height: 20)).foregroundStyle(palette.accent.color).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: title).font(.system(size: 14, weight: .semibold))
                if let text { Text(verbatim: text).font(.system(size: 12.5)).foregroundStyle(palette.secondary.color).lineLimit(4) }
            }
            .fixedSize(horizontal: text == nil, vertical: true)
            if text != nil { Spacer(minLength: 0) }
        }
    }
}

/// A minute before programs are closed.
struct ClosingPlate: View {
    let task: PlannedTask
    let title: String
    let planner: Planner

    var body: some View {
        PlateFace {
            PlateText(title: L("In a minute I will quit apps"), text: title)
            ButtonRow(buttons: [Push(title: L("In %@", Fmt.exact(900))) { planner.postpone(task) }, Push(title: L("Don't Quit")) { planner.skip(task) }])
        }
    }
}

/// Something is done. A click opens the page about it. Without a text it is one line.
struct ReportPlate: View {
    let title: String
    var text: String?
    let open: () -> Void

    var body: some View {
        Button(action: open) { PlateFace(isLine: text == nil) { PlateText(title: title, text: text) } }.buttonStyle(.plain)
    }
}
