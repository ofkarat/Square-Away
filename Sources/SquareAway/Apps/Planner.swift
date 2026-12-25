// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit

/// Does things with programs at a given time and when something happens. One timer, set to the nearest moment; between the moments nothing runs.
@MainActor
final class Planner: ObservableObject {
    @Published private(set) var tasks: [PlannedTask] { didSet { save(); schedule() } }
    /// Closing that comes within a minute: the plate asks whether it still suits.
    @Published private(set) var upcoming: PlannedTask?

    var perform: (PlannedTask) -> Void = { _ in }
    private let defaults: UserDefaults
    private let now: () -> Date
    private var timer: DispatchSourceTimer?
    /// When every rule has answered an event the last time.
    private var answered: [UUID: Date] = [:]
    private static let key = "tasks"
    static let notice: TimeInterval = 60

    init(defaults: UserDefaults, now: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.now = now
        tasks = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([PlannedTask].self, from: $0) } ?? []
    }

    private func save() { defaults.set(try? JSONEncoder().encode(tasks), forKey: Self.key) }

    /// The one that comes first by the clock.
    var next: PlannedTask? { tasks.first { $0.isOn && $0.event == nil } }

    // MARK: Changes

    func add(_ task: PlannedTask) {
        tasks.append(task)
        sort()
    }

    /// First what goes by the clock, then the rules that wait for something.
    private func sort() { tasks = tasks.filter { $0.event == nil }.sorted { $0.date < $1.date } + tasks.filter { $0.event != nil } }

    /// The same task with other words.
    func replace(_ task: PlannedTask) {
        guard let index = tasks.firstIndex(where: { $0.id == task.id }) else { return add(task) }
        if upcoming?.id == task.id { upcoming = nil }
        tasks[index] = task
        sort()
    }

    func remove(_ id: UUID) {
        tasks.removeAll { $0.id == id }
        if upcoming?.id == id { upcoming = nil }
    }

    func removeAll() {
        tasks = []
        upcoming = nil
    }

    func set(_ id: UUID, isOn: Bool) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        var task = tasks[index]
        task.isOn = isOn
        // A time that has passed while the task was off comes round again.
        if isOn, task.event == nil, task.date <= now() { task.date = task.following(now()) ?? now().addingTimeInterval(3600) }
        tasks[index] = task
        if !isOn, upcoming?.id == id { upcoming = nil }
    }

    /// "Not now": once more in a quarter of an hour, or at the next regular time.
    func postpone(_ task: PlannedTask, by seconds: TimeInterval = 900) {
        upcoming = nil
        guard let index = tasks.firstIndex(where: { $0.id == task.id }) else { return }
        if task.repetition == .never {
            tasks[index].date = now().addingTimeInterval(seconds)
        } else {
            tasks[index].date = task.following(max(now(), task.date)) ?? task.date
            var once = task
            once.id = UUID()
            once.repetition = .never
            once.date = now().addingTimeInterval(seconds)
            tasks.append(once)
        }
        sort()
    }

    func skip(_ task: PlannedTask) {
        upcoming = nil
        if task.repetition == .never { return remove(task.id) }
        guard let index = tasks.firstIndex(where: { $0.id == task.id }) else { return }
        tasks[index].date = task.following(max(now(), task.date)) ?? task.date
    }

    // MARK: Events

    /// Something has happened: the rules about it are carried out. Two of them cannot chase each other: every rule rests for a moment.
    func happened(_ kind: RuleEvent.Kind, _ app: String? = nil) {
        for task in tasks where task.isOn && task.event?.isAbout(kind, app) == true {
            if let last = answered[task.id], now().timeIntervalSince(last) < 5 { continue }
            answered[task.id] = now()
            perform(task)
        }
    }

    // MARK: Time

    /// Called at the launch, after waking up and when the clock was changed.
    func look() {
        let time = now()
        for task in tasks where task.isOn && task.event == nil && task.date <= time {
            let isLate = time.timeIntervalSince(task.date) > PlannedTask.patience
            if upcoming?.id == task.id { upcoming = nil }
            if let next = task.following(time) {
                if let index = tasks.firstIndex(where: { $0.id == task.id }) { tasks[index].date = next }
            } else {
                tasks.removeAll { $0.id == task.id }
            }
            if isLate { journal(J("A planned task was missed: the Mac was asleep or Square Away was closed")) } else { perform(task) }
        }
        let close = tasks.first { $0.isOn && $0.event == nil && $0.action.isClosing && $0.date.timeIntervalSince(time) <= Self.notice }
        if close != upcoming { upcoming = close }
        schedule()
    }

    private func schedule() {
        timer?.cancel()
        timer = nil
        let time = now()
        let moments = tasks.filter { $0.isOn && $0.event == nil }.flatMap { task -> [Date] in
            let notice = task.date.addingTimeInterval(-Self.notice)
            return task.action.isClosing && notice > time ? [notice, task.date] : [task.date]
        }
        guard let next = moments.min() else { return }
        // Strict: macOS likes to put the timers of apps without a window off.
        let timer = DispatchSource.makeTimerSource(flags: .strict, queue: .main)
        // By the clock on the wall, so that sleep and a new time do not matter.
        timer.schedule(wallDeadline: .now() + max(0.05, next.timeIntervalSince(time)), leeway: .milliseconds(300))
        timer.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.look() } }
        timer.resume()
        self.timer = timer
    }
}
