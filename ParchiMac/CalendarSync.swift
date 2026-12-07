import EventKit
import Foundation
import ParchiCore

/// Puts events ("Movie on the 3rd at 5pm") into Apple Calendar, in a
/// "Parchi" calendar, through EventKit (the same framework as Reminders).
/// Each event's identifier is stored on the item (`ekEventId`) to find it again.
final class CalendarSync {
    static let calendarName = "Parchi"
    private let store = EKEventStore()

    var access: RemindersSync.Access {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .granted
        case .notDetermined: .notAsked
        // Denied, restricted, or write-only (Parchi needs to find its events
        // again for Undo and "Clear everything", which write-only can't).
        default: .denied
        }
    }

    func requestAccess() async -> Bool {
        if access == .notAsked {
            _ = try? await store.requestFullAccessToEvents()
        }
        return access == .granted
    }

    /// Adds an event for each item the policy sends to Calendar. Returns those
    /// items with `ekEventId` filled in, to save.
    func add(_ items: [Item], policy: ReminderPolicy, photoPaths: [UUID: String] = [:]) async throws -> [Item] {
        let drafts = items
            .filter { $0.ekEventId == nil && policy.goesToCalendar($0) }
            .compactMap { item in EventDraft.make(for: item, photoPath: photoPaths[item.captureId]).map { (item, $0) } }
        guard !drafts.isEmpty, await requestAccess() else { return [] }

        let calendar = try parchiCalendar()
        var linked: [Item] = []
        for (item, draft) in drafts {
            let event = EKEvent(eventStore: store)
            event.calendar = calendar
            apply(draft, to: event)
            // `.thisEvent`: these aren't repeating events.
            try store.save(event, span: .thisEvent, commit: false)
            var linkedItem = item
            linkedItem.ekEventId = event.eventIdentifier
            linked.append(linkedItem)
        }
        try store.commit()
        return linked
    }

    /// Copies changed details onto existing events.
    func update(_ items: [Item], photoPaths: [UUID: String] = [:]) throws {
        guard access == .granted else { return }
        var changed = false
        for item in items {
            guard let event = event(for: item), let draft = EventDraft.make(for: item, photoPath: photoPaths[item.captureId]) else { continue }
            apply(draft, to: event)
            try store.save(event, span: .thisEvent, commit: false)
            changed = true
        }
        if changed { try store.commit() }
    }

    /// Deletes these items' events. Returns how many were deleted.
    @discardableResult
    func remove(_ items: [Item]) throws -> Int {
        guard access == .granted else { return 0 }
        var removed = 0
        for item in items {
            guard let event = event(for: item) else { continue }
            try store.remove(event, span: .thisEvent, commit: false)
            removed += 1
        }
        if removed > 0 { try store.commit() }
        return removed
    }

    /// Deletes the "Parchi" calendar if nothing is left in it (the user may
    /// have added their own events; those are never touched).
    func removeCalendarIfEmpty() {
        guard access == .granted,
              let calendar = store.calendars(for: .event).first(where: { $0.title == Self.calendarName })
        else { return }
        // EventKit searches at most four years at a time.
        let now = Date.now
        let predicate = store.predicateForEvents(
            withStart: now.addingTimeInterval(-2 * 365 * 86_400), end: now.addingTimeInterval(2 * 365 * 86_400),
            calendars: [calendar]
        )
        if store.events(matching: predicate).isEmpty {
            try? store.removeCalendar(calendar, commit: true)
        }
    }

    private func apply(_ draft: EventDraft, to event: EKEvent) {
        event.title = draft.title
        event.startDate = draft.start
        event.endDate = draft.end
        event.isAllDay = draft.isAllDay
        event.location = draft.location
        event.notes = draft.notes
        event.url = draft.url
        event.alarms?.forEach { event.removeAlarm($0) }
        if let alarmDate = draft.alarmDate {
            event.addAlarm(EKAlarm(absoluteDate: alarmDate))
        }
    }

    private func event(for item: Item) -> EKEvent? {
        guard let id = item.ekEventId else { return nil }
        return store.event(withIdentifier: id)
    }

    /// The "Parchi" calendar, created the first time in the same account as
    /// the user's default calendar (usually iCloud, so it reaches the iPhone).
    private func parchiCalendar() throws -> EKCalendar {
        if let existing = store.calendars(for: .event).first(where: { $0.title == Self.calendarName && $0.allowsContentModifications }) {
            return existing
        }
        let calendar = EKCalendar(for: .event, eventStore: store)
        calendar.title = Self.calendarName
        guard let source = store.defaultCalendarForNewEvents?.source
            ?? store.sources.first(where: { $0.sourceType == .local })
        else { throw RemindersSync.SyncError.noAccount }
        calendar.source = source
        try store.saveCalendar(calendar, commit: true)
        return calendar
    }
}
