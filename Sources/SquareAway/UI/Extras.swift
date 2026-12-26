// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import SwiftUI

/// The report at the lower edge.
struct NoticeView: View {
    @ObservedObject var notices: Notices
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let notice = notices.notice {
                let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
                Button { notices.hide() } label: {
                    HStack(spacing: 9) {
                        Image(systemName: notice.isTrouble ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(palette.accent.color)
                        Text(verbatim: notice.text).font(.system(size: 13, weight: .medium)).multilineTextAlignment(.leading).lineLimit(3)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(palette.panel.color, in: shape)
                    .overlay(shape.strokeBorder(palette.line.color, lineWidth: 1))
                    .shadow(color: .black.opacity(0.22), radius: 10, y: 4)
                    .contentShape(shape)
                }
                .buttonStyle(.plain)
                .frame(maxWidth: Metrics.notice)
                .padding(.horizontal, Metrics.sheetMargin)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                .id(notice.id)
            }
        }
        .animation(.easeOut(duration: 0.2), value: notices.notice)
    }
}

/// The bar at the lower edge of a page, always in view: three columns of one width. The main button stands in the last one,
/// the others before it, and what is left over tells how things are.
struct BottomBar<State: View>: View {
    let buttons: [Push]
    @ViewBuilder let state: () -> State
    @Environment(\.palette) private var palette
    @Environment(\.room) private var room

    var body: some View {
        GeometryReader { area in
            let column = max(0, (area.size.width - Metrics.gap * CGFloat(Metrics.barColumns - 1)) / CGFloat(Metrics.barColumns))
            let free = CGFloat(Metrics.barColumns - buttons.count), scale = Fit.scale(buttons.map(\.width), in: column)
            HStack(spacing: Metrics.gap) {
                if free > 0 { state().frame(width: free * column + (free - 1) * Metrics.gap, height: Metrics.bar, alignment: .leading) }
                ForEach(buttons.indices, id: \.self) { PushButton(push: buttons[$0], height: Metrics.bar, scale: scale).frame(width: column) }
            }
        }
        .frame(height: Metrics.bar)
        .frame(maxWidth: Metrics.column)
        .padding(.horizontal, room.margin)
        .padding(.top, Metrics.barTop)
        .padding(.bottom, Metrics.barBottom)
        .frame(maxWidth: .infinity)
        .background { palette.panel.color.opacity(palette.opaque ? 1 : 0.55).accessibilityHidden(true) }
        .overlay(alignment: .top) { Divide() }
    }
}

extension BottomBar where State == EmptyView {
    init(buttons: [Push]) { self.init(buttons: buttons) { EmptyView() } }
}

extension BottomBar where State == BarState {
    init(_ title: String, _ note: String? = nil, buttons: [Push]) { self.init(buttons: buttons) { BarState(title: title, note: note) } }
}

/// How things are: a line, and a lesser one under it.
struct BarState: View {
    let title: String
    var note: String?
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            // Alone it may take both lines.
            Text(verbatim: title).font(.system(size: 13, weight: .semibold)).lineLimit(note == nil ? 2 : 1)
            if let note { Text(verbatim: note).font(.system(size: 12)).foregroundStyle(palette.secondary.color) }
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityElement(children: .combine)
    }
}

/// Puts its parts in rows, as many in each as fit.
struct Flow: Layout {
    var gap: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let places = places(subviews, proposal.width ?? .infinity)
        return CGSize(width: proposal.width ?? places.map(\.maxX).max() ?? 0, height: places.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, place) in zip(subviews, places(subviews, bounds.width)) {
            view.place(at: CGPoint(x: bounds.minX + place.minX, y: bounds.minY + place.minY), proposal: ProposedViewSize(place.size))
        }
    }

    private func places(_ subviews: Subviews, _ width: CGFloat) -> [CGRect] {
        var x: CGFloat = 0, y: CGFloat = 0, height: CGFloat = 0
        return subviews.map { view in
            var size = view.sizeThatFits(.unspecified)
            size.width = min(size.width, width)
            if x > 0, x + size.width > width {
                x = 0
                y += height + gap
                height = 0
            }
            defer {
                x += size.width + gap
                height = max(height, size.height)
            }
            return CGRect(origin: CGPoint(x: x, y: y), size: size)
        }
    }
}

struct SearchField: View {
    let label: String
    @Binding var text: String
    @FocusState private var isFocused: Bool
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(palette.secondary.color).accessibilityHidden(true)
            TextField(text: $text, prompt: Text(verbatim: label).foregroundColor(palette.secondary.color)) { Text(verbatim: label) }
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($isFocused)
                .onExitCommand { text = "" }
            Button { text = "" } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 12)) }
                .buttonStyle(WordButtonStyle(tone: \.secondary))
                .accessibilityLabel(Text(verbatim: L("Remove")))
                .opacity(text.isEmpty ? 0 : 1)
                .disabled(text.isEmpty)
        }
        .padding(.horizontal, 11)
        .frame(height: Metrics.input)
        .background(palette.field.color, in: Capsule())
        .overlay(Capsule().strokeBorder(palette.line.color, lineWidth: 1))
        .contentShape(Capsule())
        .onTapGesture { isFocused = true }
    }
}

/// A slider in the colors of the theme.
struct ThemeSlider: View {
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step = 0.01
    @Environment(\.palette) private var palette
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        GeometryReader { area in
            let knob = Metrics.sliderKnob, room = area.size.width - knob
            let share = CGFloat((value - range.lowerBound) / (range.upperBound - range.lowerBound))
            ZStack(alignment: .leading) {
                Capsule().fill(palette.switchOff.color).frame(height: Metrics.sliderLine)
                Capsule().fill(palette.onFill).frame(width: room * share + knob / 2, height: Metrics.sliderLine)
                Circle().fill(.white).shadow(color: .black.opacity(0.3), radius: 1.5, y: 0.5)
                    .overlay { if palette.increased { Circle().strokeBorder(palette.line.color, lineWidth: 1) } }
                    .frame(width: knob, height: knob)
                    .offset(x: room * share)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                var part = Double((drag.location.x - knob / 2) / max(1, room))
                if direction == .rightToLeft { part = 1 - part }
                set(range.lowerBound + min(max(part, 0), 1) * (range.upperBound - range.lowerBound))
            })
        }
        .frame(height: Metrics.slider)
        .focusable(true, interactions: .activate)
        .onMoveCommand { move in
            switch move {
            case .left: set(value - step * (direction == .rightToLeft ? -1 : 1))
            case .right: set(value + step * (direction == .rightToLeft ? -1 : 1))
            case .down: set(value - step)
            case .up: set(value + step)
            default: break
            }
        }
        .accessibilityRepresentation { Slider(value: $value, in: range, step: step) { Text(verbatim: label) } }
    }

    private func set(_ new: Double) {
        let rounded = min(max((new / step).rounded() * step, range.lowerBound), range.upperBound)
        if rounded != value { value = rounded }
    }
}

/// A page or a list with nothing in it yet: a sign, what it is for, and what to press.
struct EmptyNote: View {
    let symbol: String
    let title: String
    var text: String?
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(palette.accent.color)
                .frame(width: Metrics.emptySign, height: Metrics.emptySign)
                .background(palette.button.color, in: Circle())
                .padding(.bottom, 4)
                .accessibilityHidden(true)
            Text(verbatim: title).font(.system(size: 15, weight: .semibold)).multilineTextAlignment(.center)
            if let text { Text(verbatim: text).font(.system(size: 13)).foregroundStyle(palette.secondary.color).multilineTextAlignment(.center).lineSpacing(2).frame(maxWidth: Metrics.words) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 26)
    }
}

/// A question with one action.
struct QuestionSheet: View {
    let title: String
    let text: String
    let action: String
    var isRed = false
    let close: () -> Void
    let perform: () -> Void

    var body: some View {
        SheetFace(title: title) {
            Text(verbatim: text).font(.system(size: 13)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            SheetButtons(action: action, isRed: isRed, cancel: close) { close(); perform() }
        }
    }
}

/// The buttons of a sheet at its lower corner, all as wide as the longest of them. "others": what else may stand on them later.
struct SheetBar: View {
    let buttons: [Push]
    var others: [String] = []

    var body: some View {
        let width = max(Metrics.sheetButton.width, ((buttons.map(\.title) + others).map { Fit.width($0) }.max() ?? 0) + Metrics.buttonEdges + Metrics.buttonAir)
        HStack(spacing: Metrics.gap) {
            Spacer(minLength: 0)
            ForEach(buttons.indices, id: \.self) { PushButton(push: buttons[$0], height: Metrics.sheetButton.height).frame(maxWidth: width) }
        }
        .padding(.top, 18)
    }
}

/// "Cancel" and what the sheet is for.
struct SheetButtons: View {
    let action: String
    /// Red: Return does not press it, a hand has to.
    var isRed = false
    var isReady = true
    let cancel: () -> Void
    let perform: () -> Void

    var body: some View {
        SheetBar(buttons: [Push(title: L("Cancel"), shortcut: .cancelAction, action: cancel), Push(title: action, isMain: !isRed, isRed: isRed, isReady: isReady, shortcut: isRed ? nil : .defaultAction, action: perform)])
    }
}

/// How much of something long is done.
struct Meter: View {
    let share: Double
    @Environment(\.palette) private var palette

    var body: some View {
        GeometryReader { area in
            ZStack(alignment: .leading) {
                Capsule().fill(palette.switchOff.color)
                Capsule().fill(palette.onFill).frame(width: max(Metrics.progress, area.size.width * share))
            }
        }
        .frame(height: Metrics.progress)
    }
}

/// One line to write a name in.
struct NameField: View {
    let label: String
    let hint: String
    @Binding var text: String
    /// The sheet begins with this field.
    var isFirst = true
    var height = Metrics.input
    @FocusState private var isFocused: Bool
    @Environment(\.palette) private var palette

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        TextField(text: $text, prompt: Text(verbatim: hint).foregroundColor(palette.secondary.color)) { Text(verbatim: label) }
            .textFieldStyle(.plain)
            .font(.system(size: 13.5))
            .padding(.horizontal, 11)
            .frame(height: height)
            .background(palette.field.color, in: shape)
            .overlay(shape.strokeBorder(palette.line.color, lineWidth: 1))
            .focused($isFocused)
            .onAppear { isFocused = isFirst }
    }

    static func clean(_ text: String) -> String { String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40)) }
}

/// Asks for a name.
struct NameSheet: View {
    let title: String
    @UIState private var name: String
    let done: (String?) -> Void

    init(title: String, name: String, done: @escaping (String?) -> Void) {
        self.title = title
        self.done = done
        _name = UIState(initialValue: name)
    }

    var body: some View {
        SheetFace(title: title) {
            NameField(label: L("Name"), hint: L("For example, Work"), text: $name)
            SheetButtons(action: L("Save"), isReady: !NameField.clean(name).isEmpty, cancel: { done(nil) }) { done(NameField.clean(name)) }
        }
    }
}
