import Foundation

/// Converts between `Date` (an exact moment) and the local wall-clock strings
/// exchanged with the AI ("2026-12-15" or "2026-12-15T18:00").
///
/// The AI works in the user's local time, because that's how people talk
/// ("Friday at 6"). We turn those strings into exact moments here, in the
/// user's time zone, rather than trusting the model with UTC offsets and
/// daylight-saving rules.
public enum LocalDateTime {
    /// A local date or date-time, with whether it had a time part.
    public struct Parsed: Equatable, Sendable {
        public var date: Date
        public var hasTime: Bool
    }

    /// Parses "YYYY-MM-DD", "YYYY-MM-DDTHH:MM" or "YYYY-MM-DDTHH:MM:SS".
    /// A space instead of "T" is accepted too. Returns nil for anything else,
    /// including impossible dates like "2026-02-30".
    public static func parse(_ text: String, in timeZone: TimeZone) -> Parsed? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(whereSeparator: { $0 == "T" || $0 == " " })
        guard parts.count == 1 || parts.count == 2 else { return nil }

        let dateParts = parts[0].split(separator: "-")
        guard dateParts.count == 3,
              dateParts[0].count == 4,
              let year = Int(dateParts[0]), let month = Int(dateParts[1]), let day = Int(dateParts[2])
        else { return nil }

        var hour = 0, minute = 0, second = 0
        let hasTime = parts.count == 2
        if hasTime {
            let timeParts = parts[1].split(separator: ":")
            guard timeParts.count == 2 || timeParts.count == 3,
                  let h = Int(timeParts[0]), let m = Int(timeParts[1]),
                  (0...23).contains(h), (0...59).contains(m)
            else { return nil }
            hour = h
            minute = m
            if timeParts.count == 3 {
                guard let s = Int(timeParts[2]), (0...59).contains(s) else { return nil }
                second = s
            }
        }

        let calendar = gregorian(in: timeZone)
        let components = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second)
        // `isValidDate` rejects dates like February 30th, which `date(from:)`
        // would otherwise roll over into March.
        guard components.isValidDate(in: calendar) || isSkippedByDaylightSaving(components, calendar),
              let date = calendar.date(from: components)
        else { return nil }
        return Parsed(date: date, hasTime: hasTime)
    }

    /// Formats a moment as local wall time, the same shape `parse` reads.
    public static func format(_ date: Date, hasTime: Bool, in timeZone: TimeZone) -> String {
        let c = gregorian(in: timeZone).dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let day = String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
        guard hasTime else { return day }
        return day + String(format: "T%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    /// The "current time" line sent with every request, so the AI can resolve
    /// "tomorrow" or "next Tuesday". Includes the weekday, which models need
    /// to get "next Friday" right.
    public static func describeNow(_ now: Date, in timeZone: TimeZone) -> String {
        let calendar = gregorian(in: timeZone)
        let weekday = calendar.weekdaySymbols[calendar.component(.weekday, from: now) - 1]
        return "Current local time: \(weekday) \(format(now, hasTime: true, in: timeZone)), time zone \(timeZone.identifier)."
    }

    /// A Gregorian calendar in a fixed locale and the given time zone, so
    /// results don't change with the Mac's region settings.
    public static func gregorian(in timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }

    /// When clocks spring forward, a time like 01:30 doesn't exist that day.
    /// `isValidDate` says no, but the time is still meaningful, and
    /// `date(from:)` moves it forward to the next valid moment.
    private static func isSkippedByDaylightSaving(_ components: DateComponents, _ calendar: Calendar) -> Bool {
        var dayOnly = components
        dayOnly.hour = 12
        dayOnly.minute = 0
        dayOnly.second = 0
        return dayOnly.isValidDate(in: calendar)
    }
}
