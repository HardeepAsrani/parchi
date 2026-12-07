import Foundation

/// What an event item looks like in Apple Calendar: the fields the Mac app
/// copies onto an `EKEvent`. Kept free of EventKit so it can be tested.
public struct EventDraft: Equatable, Sendable {
    public var title: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    public var location: String?
    public var notes: String?
    /// When Calendar should alert, if before the start.
    public var alarmDate: Date?
    public var url: URL?

    /// Nil for items that aren't dated events.
    public static func make(for item: Item, photoPath: String? = nil) -> EventDraft? {
        guard item.type == .event, let start = item.dueDate else { return nil }
        let isAllDay = !item.dueHasTime
        var end = item.endDate ?? start.addingTimeInterval(3600)
        if isAllDay || end <= start { end = isAllDay ? start : start.addingTimeInterval(3600) }
        let alarm = item.remindAt.flatMap { $0 < start ? $0 : nil }
        // Reuse the Reminders notes: details, context, draft, links.
        let notes = ReminderDraft.make(for: item).notes
        return EventDraft(
            title: item.title, start: start, end: end, isAllDay: isAllDay,
            location: item.entities.places.first, notes: notes, alarmDate: alarm,
            url: photoPath.map { URL(fileURLWithPath: $0) }
        )
    }
}
