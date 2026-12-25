// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// Times, dates and sizes. Units and their plural forms come from macOS, in the language of the app.
enum Fmt {
    /// Chinese and Japanese put no space between sentences.
    static var betweenSentences: String { ["ja", "zh-Hans", "zh-Hant"].contains(Loc.code) ? "" : " " }

    // MARK: Time of day and date

    /// "02:30", or "2:30 AM" with a 12-hour clock.
    static func time(_ date: Date) -> String {
        guard [.zeroToTwentyThree, .oneToTwentyFour].contains(Loc.locale.hourCycle) else { return date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: Loc.locale)) }
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    /// "Wednesday, December 23", in the order of the language.
    static func day(_ date: Date, short: Bool = false, isInside: Bool = false) -> String {
        var style = Date.FormatStyle(locale: Loc.locale, calendar: Loc.calendar)
        style.timeZone = Loc.calendar.timeZone
        let text = date.formatted(short ? style.day().month(.wide) : style.weekday(.wide).day().month(.wide))
        return short || isInside ? text : text.prefix(1).uppercased(with: Loc.locale) + text.dropFirst()
    }

    /// "Today, 23:00", "Tomorrow, 9:00" or "Monday, December 28, 9:00". "isInside": within a sentence.
    static func moment(_ date: Date, isInside: Bool = false) -> String {
        let near = Loc.calendar.isDateInToday(date) ? L("Today") : Loc.calendar.isDateInTomorrow(date) ? L("Tomorrow") : nil
        return (near.map { isInside ? $0.lowercased(with: Loc.locale) : $0 } ?? day(date, isInside: isInside)) + ", " + time(date)
    }

    // MARK: Durations

    /// The exact length for a button: "15 min", "1.5 h", "1 h 15 min 30 s".
    static func exact(_ seconds: Int, locale: Locale = Loc.locale) -> String {
        func unit(_ seconds: Int, _ unit: Duration.UnitsFormatStyle.Unit) -> String { Duration.seconds(seconds).formatted(.units(allowed: [unit], width: .abbreviated).locale(locale)) }
        let h = seconds / 3600, m = seconds / 60 % 60, s = seconds % 60
        if h > 0, m == 30, s == 0 {
            let style = Measurement<UnitDuration>.FormatStyle(width: .abbreviated, locale: locale, usage: .asProvided,
                                                              numberFormatStyle: .number.precision(.fractionLength(1)).locale(locale))
            return Measurement(value: Double(h) + 0.5, unit: UnitDuration.hours).formatted(style)
        }
        var parts: [String] = []
        if h > 0 { parts.append(unit(h * 3600, .hours)) }
        if m > 0 { parts.append(unit(m * 60, .minutes)) }
        if s > 0 || parts.isEmpty { parts.append(unit(s, .seconds)) }
        return parts.joined(separator: ["ja", "zh"].contains(locale.language.languageCode?.identifier) ? "" : " ")
    }

    static func percent(_ value: Int) -> String { (Double(value) / 100).formatted(.percent.precision(.fractionLength(0)).locale(Loc.locale)) }

    // MARK: Sizes and the past

    /// "231.1 MB".
    static func size(_ bytes: Int64) -> String { bytes.formatted(ByteCountFormatStyle(style: .file, locale: Loc.locale)) }

    /// "today", "yesterday", "3 days ago", "last month", "2 years ago": whole days, months and years, as the calendar counts them.
    static func ago(_ date: Date, now: Date = Date(), calendar: Calendar = Loc.calendar) -> String {
        let past = min(date, now), words = RelativeDateTimeFormatter()
        words.locale = Loc.locale
        words.calendar = calendar
        words.dateTimeStyle = .named
        func passed(_ unit: Calendar.Component) -> Int {
            guard let start = calendar.dateInterval(of: unit, for: past)?.start, let end = calendar.dateInterval(of: unit, for: now)?.start else { return 0 }
            return calendar.dateComponents([unit], from: start, to: end).value(for: unit) ?? 0
        }
        let days = passed(.day), months = passed(.month)
        if days < 31 { return words.localizedString(from: DateComponents(day: -days)) }
        return words.localizedString(from: months < 12 ? DateComponents(month: -months) : DateComponents(year: -passed(.year)))
    }

    // MARK: Paths and lists

    /// "~/Library/Caches". The mark keeps the first sign in its place where everything is written from right to left.
    static func path(_ path: String) -> String { "\u{200E}" + (path as NSString).abbreviatingWithTildeInPath }

    /// "Mail, Notes, Safari".
    static func list(_ words: [String]) -> String {
        let separator: String
        switch Loc.locale.language.languageCode?.identifier {
        case "ja", "zh": separator = "、"
        case "ar": separator = "، "
        default: separator = ", "
        }
        return words.joined(separator: separator)
    }
}
