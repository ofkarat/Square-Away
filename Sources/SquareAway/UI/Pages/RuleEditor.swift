// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import SwiftUI

/// A rule in three steps: when, what and with what. Under them it stands as it will stand in the list.
/// The sheet has one size, whatever is chosen.
struct RuleEditor: View {
    enum Step: Int, CaseIterable { case when, what, with }
    private enum Deed: CaseIterable { case open, hide, close, arrange }
    private enum Scope: Hashable { case all, except, chosen, page, set(UUID) }
    private enum When: Hashable { case at, after, event(RuleEvent.Kind) }

    @ObservedObject var settings: Settings
    let keeper: Housekeeper
    let task: PlannedTask?
    let close: () -> Void
    @UIState private var step: Step
    @UIState private var deed: Deed
    @UIState private var scope: Scope
    @UIState private var chosen: Set<String>
    @UIState private var address: String
    @UIState private var browser: String?
    @UIState private var when: When
    @UIState private var delay = 3600
    @UIState private var time: Date
    @UIState private var repetition: PlannedTask.Repetition
    /// The program the rule waits for.
    @UIState private var trigger: String
    @UIState private var display: DisplayTarget?
    @Environment(\.palette) private var palette

    private static let delays = [1, 5, 10, 15, 30, 45, 60, 90, 120, 180, 240, 360, 480].map { $0 * 60 }

    init(settings: Settings, keeper: Housekeeper, task: PlannedTask?, step: Step = .when, close: @escaping () -> Void) {
        self.settings = settings
        self.keeper = keeper
        self.task = task
        self.close = close
        let deed: Deed, scope: Scope
        switch task?.action {
        case .open: deed = .open
        case .hide, .hideOthers: deed = .hide
        case .arrange: deed = .arrange
        case .close, .closeOthers, nil: deed = .close
        }
        if let task {
            if let set = task.set, settings.sets.contains(where: { $0.id == set }) { scope = .set(set) } else if task.pages?.isEmpty == false { scope = .page } else { scope = task.action.isAboutOthers ? task.apps.isEmpty ? .all : .except : .chosen }
        } else { scope = .all }
        _step = UIState(initialValue: step)
        _deed = UIState(initialValue: deed)
        _scope = UIState(initialValue: scope)
        _chosen = UIState(initialValue: Set(task?.apps.map(\.id) ?? []))
        _address = UIState(initialValue: task?.pages?.first?.address ?? "")
        _browser = UIState(initialValue: task?.pages?.first?.browser)
        _when = UIState(initialValue: task?.event.map { .event($0.kind) } ?? .at)
        _time = UIState(initialValue: task.flatMap { $0.event == nil ? $0.date : nil } ?? Calendar.current.date(bySettingHour: 23, minute: 0, second: 0, of: Date()) ?? Date())
        _repetition = UIState(initialValue: task?.repetition ?? .never)
        _trigger = UIState(initialValue: task?.event?.app?.id ?? "")
        _display = UIState(initialValue: task?.display)
    }

    var body: some View {
        SheetFace(title: keeper.planner.tasks.contains { $0.id == task?.id } ? L("Change") : L("New rule"), width: Metrics.editor) {
            HStack(spacing: 10) {
                VStack(spacing: Metrics.gap) { ForEach(Step.allCases, id: \.self) { card($0) } }.frame(width: Metrics.step.width)
                Well { panel }
            }
            .frame(height: Metrics.steps)
            Sample(title: PlanTab.title(draft, keeper), note: PlanTab.note(draft), symbol: draft.action.symbol).padding(.top, 12)
            SheetButtons(action: L("Save"), isReady: isReady, cancel: close) { keeper.planner.replace(draft); close() }
        }
        .onChange(of: deed) {
            // Nothing can be opened "except", and a page cannot be hidden.
            if deed == .open, scope == .all || scope == .except { scope = settings.sets.first.map { .set($0.id) } ?? .chosen }
            if deed == .hide, scope == .page { scope = .all }
        }
    }

    // MARK: The three cards

    private func card(_ step: Step) -> some View {
        let face = face(step), title = [L("When"), L("What to do"), L("With what")][step.rawValue]
        return StepCard(heading: "\(step.rawValue + 1). " + title.uppercased(with: Loc.locale), symbol: face.symbol, title: face.title, note: face.note, isMissing: !isReady(step), isChosen: self.step == step) { self.step = step }
            // The windows are arranged all at once.
            .disabled(step == .with && deed == .arrange)
    }

    private func face(_ step: Step) -> (symbol: String, title: String, note: String?) {
        switch step {
        case .when:
            switch when {
            case .at: return ("clock", repetition.title, L("at %@", Fmt.time(time)))
            case .after: return ("timer", L("By timer"), L("In %@", Fmt.exact(delay)))
            case .event(let kind): return (kind.symbol, kind.short, kind.needsApp ? triggers.first { $0.id == trigger }?.name ?? L("Choose an app") : L("Every time it happens"))
            }
        case .what:
            // Only what goes by the clock can be asked about beforehand.
            if deed == .close { return (symbol(deed), title(deed), isEvent ? nil : L("I ask a minute before")) }
            return (symbol(deed), title(deed), note(deed))
        case .with:
            guard deed != .arrange else { return ("macwindow", L("All windows"), settings.layout.title) }
            let name = scopes.first { $0.value == scope }?.title ?? ""
            switch scope {
            case .all: return ("square.grid.2x2", name, nil)
            case .except, .chosen: return ("square.grid.2x2", name, apps.isEmpty ? L("Choose an app") : L("apps: %ld", apps.count))
            case .page: return ("globe", name, PageRef.url(address) == nil ? L("Address of the page") : PageRef(address: address).title)
            case .set: return (set?.look.symbol ?? "square.stack.3d.up", name, set.flatMap { $0.apps.isEmpty ? nil : L("apps: %ld", $0.apps.count) })
            }
        }
    }

    private var isEvent: Bool { if case .event = when { return true } else { return false } }
    private var set: AppSet? { if case .set(let id) = scope { return settings.sets.first { $0.id == id } } else { return nil } }

    // MARK: The panel next to them

    @ViewBuilder private var panel: some View {
        switch step {
        case .when: moments
        case .what: deeds
        case .with: subjects
        }
    }

    private var moments: some View {
        let clock = L("By the clock"), timer = L("By timer")
        // The longest words set the size of the letters for all.
        let scale = Fit.scale(([clock, timer] + RuleEvent.Kind.allCases.map(\.short)).map { Fit.width($0, 13, .medium) }, in: Metrics.stepWord)
        return VStack(spacing: 12) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 2), spacing: 6) {
                tile("clock", clock, .at, scale)
                tile("timer", timer, .after, scale)
                ForEach(RuleEvent.Kind.allCases, id: \.self) { tile($0.symbol, $0.short, .event($0), scale) }
            }
            Divide()
            HStack(spacing: Metrics.rowGap) {
                switch when {
                case .at:
                    TimeField(time: $time).frame(width: Metrics.time)
                    Spacer(minLength: 0)
                    PopUp(label: L("When"), choices: PlannedTask.Repetition.allCases.map { ($0, $0.title) }, selection: $repetition).frame(width: Metrics.field.width)
                case .after:
                    Spacer(minLength: 0)
                    PopUp(label: L("When"), choices: Self.delays.map { ($0, Fmt.exact($0)) }, selection: $delay).frame(width: Metrics.field.width)
                case .event(let kind):
                    if kind.needsApp {
                        Text(verbatim: L("Which app")).font(.system(size: 13, weight: .medium))
                        Spacer(minLength: 0)
                        PopUp(label: L("Which app"), choices: [("", L("Choose an app"))] + triggers.map { ($0.id, $0.name) }, selection: $trigger, picture: { $0.isEmpty ? nil : keeper.apps.smallIcon($0) }).frame(width: Metrics.field.width)
                    } else {
                        Text(verbatim: L("Every time it happens")).font(.system(size: 13)).foregroundStyle(palette.secondary.color)
                        Spacer(minLength: 0)
                    }
                }
            }
            .frame(height: Metrics.field.height)
            Spacer(minLength: 0)
        }
        .padding(12)
    }

    private func tile(_ symbol: String, _ title: String, _ value: When, _ scale: CGFloat) -> some View {
        Button { when = value } label: {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 13, weight: .medium)).foregroundStyle((when == value ? palette.text : palette.accent).color).frame(width: Metrics.mark)
                Text(verbatim: title).font(.system(size: 13 * scale, weight: .medium)).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 9)
        }
        .buttonStyle(ChoiceStyle(isChosen: when == value, height: Metrics.stepTile))
        .accessibilityAddTraits(when == value ? .isSelected : [])
    }

    private var deeds: some View {
        VStack(spacing: 7) {
            ForEach(Deed.allCases, id: \.self) { item in
                Button { deed = item } label: {
                    HStack(spacing: Metrics.rowGap) {
                        SignTile { Image(systemName: symbol(item)).font(.system(size: 13, weight: .medium)).foregroundStyle((deed == item ? palette.text : palette.accent).color) }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: title(item)).font(.system(size: 13, weight: .semibold))
                            Text(verbatim: note(item)).font(.system(size: 11.5)).lineLimit(2).minimumScaleFactor(0.8)
                        }
                        Spacer(minLength: 0)
                    }
                    .multilineTextAlignment(.leading)
                    .padding(.horizontal, 12)
                }
                .buttonStyle(ChoiceStyle(isChosen: deed == item, height: Metrics.stepRow))
                .accessibilityAddTraits(deed == item ? .isSelected : [])
            }
        }
        .padding(12)
    }

    private func title(_ deed: Deed) -> String { [Deed.open: AppAction.open, .hide: .hide, .close: .close, .arrange: .arrange][deed]?.title ?? "" }
    private func symbol(_ deed: Deed) -> String { [Deed.open: AppAction.open, .hide: .hide, .close: .close, .arrange: .arrange][deed]?.symbol ?? "" }

    private func note(_ deed: Deed) -> String {
        switch deed {
        case .open: return L("Apps, a page or a set")
        case .hide: return L("Out of sight, but still working")
        case .close: return L("By the clock: I ask a minute before")
        case .arrange: return L("The way it is chosen on the page “Windows”")
        }
    }

    private var subjects: some View {
        VStack(alignment: .leading, spacing: 9) {
            PopUp(label: L("With what"), choices: scopes, selection: $scope).padding(.horizontal, 12)
            switch scope {
            case .all: EmptyView()
            case .except, .chosen: ProgramPicker(apps: keeper.apps, chosen: $chosen, isBare: true).padding(.horizontal, 12)
            case .page: PageField(address: $address, browser: $browser).padding(.horizontal, 12)
            case .set:
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 10) {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: Metrics.program), spacing: Metrics.programGap)], spacing: Metrics.programGap) {
                            ForEach(set?.apps ?? []) { app in AppTile(name: app.name, image: keeper.apps.icon(app.id), isChosen: false) {} }
                        }
                        .allowsHitTesting(false)
                        if let set { SetLabels(set: set) }
                    }
                    .padding(.horizontal, 12)
                }
            }
            if deed == .open {
                Spacer(minLength: 0)
                HStack(spacing: Metrics.rowGap) {
                    Text(verbatim: L("Which display")).font(.system(size: 13, weight: .medium)).lineLimit(2).minimumScaleFactor(0.75)
                    Spacer(minLength: 0)
                    PopUp(label: L("Which display"), choices: [(DisplayTarget?.none, L("Where it opens"))] + DisplayTarget.choices(Display.all(), with: display).map { ($0, $0.title) }, selection: $display).frame(width: Metrics.browser + Metrics.field.width / 2)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .overlay(alignment: .top) { Divide() }
            }
        }
        .padding(.top, 12)
    }

    private var scopes: [(value: Scope, title: String)] {
        let sets = settings.sets.map { (value: Scope.set($0.id), title: L("Set “%@”", $0.name)) }
        let all = [(value: Scope.all, title: L("All apps")), (value: Scope.except, title: L("All except chosen"))], some = [(value: Scope.chosen, title: L("Only chosen"))], page = [(value: Scope.page, title: L("A page in the browser"))]
        switch deed {
        case .open: return sets + some + page
        case .hide, .arrange: return all + sets + some
        case .close: return all + sets + some + page
        }
    }

    // MARK: What comes out

    /// The program of the rule stays in the list even when it is not on this Mac any more.
    private var triggers: [AppRef] {
        let all = keeper.apps.installed.map(\.ref)
        return all + [task?.event?.app].compactMap { $0 }.filter { app in !all.contains { $0.id == app.id } }
    }

    /// The chosen programs, with those that are not on this Mac just now.
    private var apps: [AppRef] {
        let known = ProgramPicker.refs(chosen, keeper.apps)
        return known + (task?.apps ?? []).filter { app in chosen.contains(app.id) && !known.contains { $0.id == app.id } }
    }

    private func isReady(_ step: Step) -> Bool {
        switch step {
        case .when: if case .event(let kind) = when, kind.needsApp { return !trigger.isEmpty } else { return true }
        case .what: return true
        case .with:
            guard deed != .arrange else { return true }
            switch scope {
            case .chosen, .except: return !chosen.isEmpty
            case .page: return PageRef.url(address) != nil
            case .all, .set: return true
            }
        }
    }

    private var isReady: Bool { Step.allCases.allSatisfy { isReady($0) } }

    /// The rule as it is now.
    private var draft: PlannedTask {
        let now = Date()
        var new = task ?? PlannedTask(action: .close, apps: [], date: now)
        (new.set, new.pages, new.apps, new.event, new.repetition, new.isOn) = (nil, nil, [], nil, .never, true)
        new.display = deed == .open ? display : nil
        if deed != .arrange {
            switch scope {
            case .all: break
            case .except, .chosen: new.apps = apps
            case .page: if PageRef.url(address) != nil { new.pages = [PageRef(address: address.trimmingCharacters(in: .whitespacesAndNewlines), browser: browser)] }
            case .set(let id): (new.set, new.apps) = (id, set?.apps ?? [])
            }
        }
        // "All except" without a choice is not "all" yet.
        let isAboutOthers = scope == .all || scope == .except && !new.apps.isEmpty
        switch deed {
        case .open: new.action = .open
        case .hide: new.action = isAboutOthers ? .hideOthers : .hide
        case .close: new.action = isAboutOthers ? .closeOthers : .close
        case .arrange: new.action = .arrange
        }
        switch when {
        case .after: new.date = now.addingTimeInterval(TimeInterval(delay))
        case .at:
            let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
            new.date = PlannedTask.first(hour: parts.hour ?? 0, minute: parts.minute ?? 0, repetition, now: now) ?? now
            new.repetition = repetition
        case .event(let kind): new.event = RuleEvent(kind: kind, app: kind.needsApp ? triggers.first { $0.id == trigger } : nil)
        }
        return new
    }
}

extension RuleEvent.Kind {
    /// For a tile.
    var short: String {
        switch self {
        case .opened: return L("An app opened")
        case .quit: return L("An app quit")
        case .displayAdded: return L("Display connected")
        case .displayRemoved: return L("Display disconnected")
        case .pluggedIn: return L("Mac plugged in")
        case .onBattery: return L("Mac on battery")
        case .woke: return L("Mac woke up")
        case .login: return L("Logged in")
        }
    }

    var symbol: String {
        switch self {
        case .opened: return "arrow.up.square"
        case .quit: return "xmark.square"
        case .displayAdded: return "display"
        case .displayRemoved: return "display.trianglebadge.exclamationmark"
        case .pluggedIn: return "powerplug"
        case .onBattery: return "battery.50percent"
        case .woke: return "sun.max"
        case .login: return "person"
        }
    }
}

// MARK: - The parts

/// The darker place where the choices of a step lie.
private struct Well<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @Environment(\.palette) private var palette

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.blockCorner, style: .continuous)
        content()
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(palette.well.color, in: shape)
            .clipShape(shape)
            .overlay(shape.strokeBorder(palette.line.color, lineWidth: 1))
    }
}

/// One step: its number, and what is chosen in it or still missing.
private struct StepCard: View {
    let heading: String
    let symbol: String
    let title: String
    let note: String?
    let isMissing: Bool
    let isChosen: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) { EmptyView() }
            .buttonStyle(Style(card: self))
            .accessibilityLabel(Text(verbatim: [heading, title, note].compactMap { $0 }.joined(separator: ", ")))
            .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private struct Style: ButtonStyle {
        let card: StepCard
        func makeBody(configuration: Configuration) -> some View { Face(card: card, isPressed: configuration.isPressed) }
    }

    private struct Face: View {
        let card: StepCard
        let isPressed: Bool
        @Environment(\.palette) private var palette
        @Environment(\.isEnabled) private var isEnabled
        @UIState private var isHovered = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: Metrics.blockCorner, style: .continuous), tile = RoundedRectangle(cornerRadius: 8, style: .continuous)
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: card.heading).font(.system(size: 11.5, weight: .semibold)).foregroundStyle((card.isChosen ? palette.accent : palette.secondary).color).lineLimit(1).minimumScaleFactor(0.7)
                HStack(spacing: 9) {
                    Image(systemName: card.symbol)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle((card.isChosen ? palette.onText : palette.accent).color)
                        .frame(width: Metrics.tile, height: Metrics.tile)
                        .background { if card.isChosen { tile.fill(palette.onFill) } else { tile.fill(palette.button.color) } }
                    VStack(alignment: .leading, spacing: 1) {
                        title
                        if let note = card.note { Text(verbatim: note).font(.system(size: 11.5)).foregroundStyle((card.isMissing ? palette.accent : palette.secondary).color).lineLimit(lines.note).minimumScaleFactor(0.75) }
                    }
                    Spacer(minLength: 0)
                }
                .multilineTextAlignment(.leading)
                // Two lines or three: the sign stays where it is.
                .frame(height: Metrics.stepText)
            }
            .opacity(isEnabled ? 1 : 0.5)
            .padding(.horizontal, 12)
            .frame(width: Metrics.step.width, height: Metrics.step.height)
            .background { shape.fill((card.isChosen ? palette.chosen : isPressed ? palette.buttonPressed : isHovered && isEnabled ? palette.button : palette.card).color) }
            .overlay(shape.strokeBorder(palette.line.color, lineWidth: 1))
            .contentShape(shape)
            .onHover { isHovered = $0 }
        }

        private var title: some View {
            Text(verbatim: card.title)
                .font(.system(size: 13 * lines.scale, weight: .semibold))
                .lineLimit(lines.title)
                .minimumScaleFactor(0.65)
                .layoutPriority(1)
        }

        /// A card has three lines: the title takes two of them or the note does, whichever leaves the smallest letters larger.
        private var lines: (title: Int, note: Int, scale: CGFloat) {
            let room = Metrics.stepTitle, note = card.note.map { Fit.width($0, 11.5, .regular) } ?? 0
            let one = Fit.scale([Fit.width(card.title)], in: room), two = Fit.scale(card.title.split(separator: " ").map { Fit.width(String($0)) }, in: room)
            if note <= room { return (2, 1, two) }
            return one < min(two, room / note) ? (2, 1, two) : (1, 2, one)
        }
    }
}

/// One of several answers in a panel.
private struct ChoiceStyle: ButtonStyle {
    let isChosen: Bool
    let height: CGFloat

    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, isChosen: isChosen, height: height) }

    private struct Face: View {
        let configuration: Configuration
        let isChosen: Bool
        let height: CGFloat
        @Environment(\.palette) private var palette
        @UIState private var isHovered = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
            configuration.label
                .symbolRenderingMode(.monochrome)
                .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
                .background { shape.fill((isChosen ? palette.trackSelected : configuration.isPressed ? palette.buttonPressed : isHovered ? palette.buttonHover : palette.button).color).shadow(color: .black.opacity(isChosen && !palette.look.isDark ? 0.16 : 0), radius: 1.5, y: 1) }
                .contentShape(shape)
                .onHover { isHovered = $0 }
        }
    }
}

/// How the rule will look in the list.
private struct Sample: View {
    let title: String
    let note: String
    let symbol: String
    @Environment(\.palette) private var palette

    var body: some View {
        Card(padding: 0) {
            HStack(spacing: Metrics.rowGap) {
                SignTile { Image(systemName: symbol).font(.system(size: 13, weight: .medium)) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: title).font(.system(size: 13, weight: .medium))
                    Text(verbatim: note).font(.system(size: 11.5)).foregroundStyle(palette.secondary.color)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Metrics.rowMargin)
            .frame(height: Metrics.sample)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The time of day with the two small arrows of macOS, on a field like the others.
private struct TimeField: View {
    @Binding var time: Date
    @Environment(\.palette) private var palette

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.fieldCorner, style: .continuous)
        Picker(time: $time, tone: palette.text)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, 8)
            .padding(.trailing, 5)
            .frame(maxWidth: .infinity, minHeight: Metrics.field.height, maxHeight: Metrics.field.height)
            .background(palette.button.color, in: shape)
            .overlay(shape.strokeBorder(palette.line.color, lineWidth: 1))
    }

    private struct Picker: NSViewRepresentable {
        @Binding var time: Date
        let tone: Tone

        func makeCoordinator() -> Target { Target() }

        func makeNSView(context: Context) -> NSDatePicker {
            let picker = NSDatePicker()
            picker.datePickerStyle = .textFieldAndStepper
            picker.datePickerElements = .hourMinute
            picker.isBezeled = false
            picker.isBordered = false
            picker.drawsBackground = false
            picker.focusRingType = .none
            picker.setContentHuggingPriority(.defaultLow, for: .horizontal)
            picker.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
            picker.target = context.coordinator
            picker.action = #selector(Target.change)
            picker.setAccessibilityLabel(L("Time"))
            return picker
        }

        func updateNSView(_ picker: NSDatePicker, context: Context) {
            context.coordinator.choose = { time = $0 }
            picker.locale = Loc.locale
            picker.textColor = tone.native
            if picker.dateValue != time { picker.dateValue = time }
        }

        final class Target: NSObject {
            var choose: (Date) -> Void = { _ in }
            @objc func change(_ picker: NSDatePicker) { choose(picker.dateValue) }
        }
    }
}
