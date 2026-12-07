import Foundation

/// The morning summary: what's due today, what's overdue, and how many
/// questions are waiting.
public struct Digest: Equatable, Sendable {
    public var today: [Item]
    public var overdue: [Item]
    public var questionCount: Int

    public init(today: [Item], overdue: [Item], questionCount: Int) {
        self.today = today
        self.overdue = overdue
        self.questionCount = questionCount
    }

    /// e.g. "3 things today, 1 overdue, 1 quick question."
    public var summary: String {
        var parts: [String] = []
        if !today.isEmpty { parts.append("\(today.count) \(today.count == 1 ? "thing" : "things") today") }
        if !overdue.isEmpty { parts.append("\(overdue.count) overdue") }
        if questionCount > 0 { parts.append("\(questionCount) quick \(questionCount == 1 ? "question" : "questions")") }
        return parts.joined(separator: ", ") + "."
    }

    /// Builds the digest, or returns nil when there's nothing to report
    /// (the brief says to send nothing then).
    public static func build(
        items: [Item], now: Date, timeZone: TimeZone, policy: QuestionPolicy = .init()
    ) -> Digest? {
        let calendar = LocalDateTime.gregorian(in: timeZone)
        let startOfToday = calendar.startOfDay(for: now)
        guard let startOfTomorrow = calendar.date(byAdding: .day, value: 1, to: startOfToday) else { return nil }

        var today: [Item] = []
        var overdue: [Item] = []
        for item in items where item.state == .open && !Overview.hasEnded(item, now: now) {
            guard let when = item.dueDate ?? item.remindAt else { continue }
            if item.type == .event {
                // Events are never overdue; today's still to come count as today.
                if when < startOfTomorrow { today.append(item) }
                continue
            }
            let hasTime = item.dueDate == nil ? true : item.dueHasTime
            // An all-day item is overdue only once its day has passed; a timed
            // one as soon as its time has.
            let isOverdue = hasTime ? when < now : when < startOfToday
            if isOverdue {
                overdue.append(item)
            } else if when < startOfTomorrow {
                today.append(item)
            }
        }

        let questions = QuestionRules.pending(items, policy: policy).count
        guard !today.isEmpty || !overdue.isEmpty || questions > 0 else { return nil }

        let byDate: (Item, Item) -> Bool = { ($0.dueDate ?? $0.remindAt ?? .distantPast) < ($1.dueDate ?? $1.remindAt ?? .distantPast) }
        return Digest(today: today.sorted(by: byDate), overdue: overdue.sorted(by: byDate), questionCount: questions)
    }
}

/// When the morning digest goes out: once a day, at or after the chosen time.
public enum DigestSchedule {
    /// A day as "YYYY-MM-DD" in the user's time zone, to remember which day
    /// the digest was last sent.
    public static func dayKey(_ date: Date, timeZone: TimeZone) -> String {
        LocalDateTime.format(date, hasTime: false, in: timeZone)
    }

    /// Whether to send now: it's on, today's time has come, and it hasn't gone
    /// out today yet. If the Mac was asleep at 8:00, it goes out when it wakes.
    public static func isDue(
        now: Date, hour: Int, minute: Int, lastSentDay: String?, enabled: Bool, timeZone: TimeZone
    ) -> Bool {
        guard enabled else { return false }
        let calendar = LocalDateTime.gregorian(in: timeZone)
        guard let sendTime = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: now) else { return false }
        return now >= sendTime && lastSentDay != dayKey(now, timeZone: timeZone)
    }

    /// The notification text: the summary, then up to three things for today.
    public static func notificationText(for digest: Digest) -> (title: String, body: String) {
        let names = (digest.overdue + digest.today).prefix(3).map(\.title)
        let body = names.isEmpty ? digest.summary : digest.summary + " " + names.joined(separator: ", ")
        return ("Good morning", body)
    }
}
