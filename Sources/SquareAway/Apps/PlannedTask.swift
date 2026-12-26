// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// A program as Square Away remembers it.
struct AppRef: Codable, Hashable, Identifiable {
    var id: String
    var name: String
}

/// Programs, pages and files that are opened and closed together.
struct AppSet: Codable, Equatable, Identifiable {
    /// What a click on the set in the menu bar and its keys do.
    enum Deed: String, Codable, CaseIterable { case toggle, open, close, alone }

    var id = UUID()
    var name: String
    var apps: [AppRef]
    var pages: [PageRef] = []
    var files: [FileRef] = []
    var look = SetLook()
    var deed = Deed.toggle

    init(id: UUID = UUID(), name: String, apps: [AppRef], pages: [PageRef] = [], files: [FileRef] = [], look: SetLook = SetLook()) {
        (self.id, self.name, self.apps, self.pages, self.files, self.look) = (id, name, apps, pages, files, look)
    }

    /// The sets of version 2.0 had only programs, and those up to 3.2 no files.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        apps = try values.decode([AppRef].self, forKey: .apps)
        pages = (try? values.decodeIfPresent([PageRef].self, forKey: .pages)) ?? []
        files = (try? values.decodeIfPresent([FileRef].self, forKey: .files)) ?? []
        look = (try? values.decodeIfPresent(SetLook.self, forKey: .look)) ?? SetLook()
        deed = (try? values.decodeIfPresent(Deed.self, forKey: .deed)) ?? .toggle
    }
}

enum AppAction: String, Codable, CaseIterable {
    case open, hide = "minimize", close, hideOthers, closeOthers, arrange

    /// Closing asks a minute before.
    var isClosing: Bool { self == .close || self == .closeOthers }
    /// It is about all open programs but the named ones.
    var isAboutOthers: Bool { self == .hideOthers || self == .closeOthers }
}

/// Something that happens on the Mac by itself.
struct RuleEvent: Codable, Equatable {
    enum Kind: String, Codable, CaseIterable {
        case opened, quit, displayAdded, displayRemoved, pluggedIn, onBattery, woke, login

        var needsApp: Bool { self == .opened || self == .quit }
    }

    var kind: Kind
    /// Which program has been opened or closed.
    var app: AppRef?

    func isAbout(_ kind: Kind, _ app: String?) -> Bool { self.kind == kind && (!kind.needsApp || self.app?.id == app) }
}

/// Something to be done with programs by itself: at a time, after a while, or when something happens.
struct PlannedTask: Codable, Equatable, Identifiable {
    enum Repetition: String, Codable, CaseIterable {
        case never, daily, workdays, weekend

        /// 1 is Sunday, as in the calendar of macOS.
        func includes(_ weekday: Int) -> Bool {
            switch self {
            case .never, .daily: return true
            case .workdays: return (2...6).contains(weekday)
            case .weekend: return weekday == 1 || weekday == 7
            }
        }
    }

    var id = UUID()
    var action: AppAction
    var apps: [AppRef]
    /// Pages in place of programs.
    var pages: [PageRef]?
    /// The set the programs come from: what is changed in it later holds here too.
    var set: UUID?
    /// What is opened goes to this display. Nil: it stays where it opens.
    var display: DisplayTarget?
    /// The next time. It does not matter when the task waits for an event.
    var date: Date
    var repetition = Repetition.never
    /// Nil: the task goes by the clock.
    var event: RuleEvent?
    var isOn = true

    /// A Mac that was asleep at the time does not catch up later than this.
    static let patience: TimeInterval = 180

    /// The same time of day on the next suitable day; nil when the task was for one time only.
    func following(_ now: Date, calendar: Calendar = .current) -> Date? {
        guard repetition != .never else { return nil }
        let time = calendar.dateComponents([.hour, .minute], from: date)
        var day = now
        for _ in 0..<8 {
            guard let next = calendar.nextDate(after: day, matching: time, matchingPolicy: .nextTime) else { return nil }
            if repetition.includes(calendar.component(.weekday, from: next)) { return next }
            day = next
        }
        return nil
    }

    /// The first time for a time of day: today, if it is still ahead.
    static func first(hour: Int, minute: Int, _ repetition: Repetition, now: Date, calendar: Calendar = .current) -> Date? {
        guard let today = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: now) else { return nil }
        if today > now, repetition.includes(calendar.component(.weekday, from: today)) { return today }
        var task = PlannedTask(action: .close, apps: [], date: today)
        task.repetition = repetition == .never ? .daily : repetition
        return task.following(now, calendar: calendar)
    }
}
