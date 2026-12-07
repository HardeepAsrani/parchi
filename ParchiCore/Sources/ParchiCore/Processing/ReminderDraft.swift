import Foundation

/// What an item looks like as an Apple Reminders entry: the fields the Mac app
/// copies onto an `EKReminder`. Kept here, free of EventKit, so it can be tested.
public struct ReminderDraft: Equatable, Sendable {
    public var title: String
    public var notes: String?
    /// The due date. Day-only items have no hour or minute, which Reminders
    /// shows as an all-day reminder.
    public var dueDateComponents: DateComponents?
    /// When Reminders should notify.
    public var alarmDate: Date?
    /// A link on the reminder, e.g. to the photo the item came from. Reminders
    /// shows it under the title; on the Mac, clicking opens the photo.
    public var url: URL?

    /// The draft for an item. Items without a date get a reminder with no
    /// due date (whether they go to Reminders at all is `ReminderPolicy`'s call).
    public static func make(for item: Item, photoPath: String? = nil) -> ReminderDraft {
        let timeZone = TimeZone(identifier: item.timeZone) ?? .current
        let calendar = LocalDateTime.gregorian(in: timeZone)

        var due: DateComponents?
        if let dueDate = item.dueDate {
            due = components(of: dueDate, hasTime: item.dueHasTime, calendar: calendar)
        } else if let remindAt = item.remindAt {
            // No due date, only a nudge: show it on that day and time.
            due = components(of: remindAt, hasTime: true, calendar: calendar)
        }

        return ReminderDraft(
            title: item.title, notes: notes(for: item), dueDateComponents: due, alarmDate: item.remindAt,
            url: photoPath.map { URL(fileURLWithPath: $0) }
        )
    }

    private static func components(of date: Date, hasTime: Bool, calendar: Calendar) -> DateComponents {
        var parts = calendar.dateComponents(
            hasTime ? [.year, .month, .day, .hour, .minute] : [.year, .month, .day], from: date
        )
        if hasTime { parts.timeZone = calendar.timeZone }
        return parts
    }

    private static func notes(for item: Item) -> String? {
        var lines: [String] = []
        if let details = item.details { lines.append(details) }
        if let label = item.label { lines.append("Context: \(label)") }
        let contacts = item.entities.phones + item.entities.emails + item.entities.urls
        // Skip details already in the title, e.g. a number in "Raj: 07700 900123".
        let extra = contacts.filter { !item.title.contains($0) && !(item.details ?? "").contains($0) }
        if !extra.isEmpty { lines.append(extra.joined(separator: "\n")) }
        if let enrichment = item.enrichment, enrichment.status == .done {
            if let draft = enrichment.draftText { lines.append("Draft message:\n\(draft)") }
            if let contact = enrichment.contact { lines.append("Contact: \(contact)") }
            if let price = enrichment.price, let checked = enrichment.checkedAt {
                let day = checked.formatted(.dateTime.day().month(.abbreviated))
                lines.append("About \(price)\(enrichment.priceSource.map { " at \($0)" } ?? ""), checked \(day)")
            }
            if !enrichment.links.isEmpty {
                lines.append(enrichment.links.map { "\($0.title) (\($0.domain)): \($0.url)" }.joined(separator: "\n"))
            }
        }
        lines.append("Added by Parchi")
        return lines.joined(separator: "\n\n")
    }
}
