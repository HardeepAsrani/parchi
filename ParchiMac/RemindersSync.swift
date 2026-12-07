import EventKit
import Foundation
import ParchiCore

/// Connects Parchi to Apple Reminders through EventKit, Apple's framework for
/// Reminders and Calendar data. Reminders then gives us notifications, iPhone
/// and Watch sync, and Siri, without building any of that ourselves.
///
/// EventKit terms: a reminders *list* is an `EKCalendar`, and each entry is an
/// `EKReminder`. Parchi keeps its items in its own "Parchi" list, and stores
/// each reminder's identifier on the item (`ekReminderId`) to find it again.
final class RemindersSync {
    enum Access: Equatable {
        case notAsked
        case granted
        case denied
    }

    enum SyncError: LocalizedError {
        case noAccount

        var errorDescription: String? {
            "There's no Reminders account to add a list to. Open Reminders once, then try again."
        }
    }

    static let listName = "Parchi"
    static let shoppingListName = "Parchi Shopping"
    private let store = EKEventStore()

    var access: Access {
        switch EKEventStore.authorizationStatus(for: .reminder) {
        case .fullAccess: .granted
        case .notDetermined: .notAsked
        // Denied, restricted by a parent or admin, or write-only (which
        // applies to calendars, not reminders).
        default: .denied
        }
    }

    /// Shows macOS's permission prompt the first time; afterwards macOS
    /// remembers the answer, and only System Settings can change it.
    func requestAccess() async -> Bool {
        if access == .notAsked {
            _ = try? await store.requestFullAccessToReminders()
        }
        return access == .granted
    }

    /// Adds a reminder for each item the policy sends to Reminders and that
    /// doesn't have one yet. Returns those items with `ekReminderId` filled
    /// in, to save.
    /// `photoPaths` maps capture ids to their photo, so a reminder made from a
    /// photo links to it.
    func add(_ items: [Item], policy: ReminderPolicy, photoPaths: [UUID: String] = [:]) async throws -> [Item] {
        let routed = items
            .filter { $0.ekReminderId == nil }
            .compactMap { item in policy.list(for: item).map { (item, $0) } }
        guard !routed.isEmpty, await requestAccess() else { return [] }

        var linked: [Item] = []
        for (item, listKind) in routed {
            let draft = ReminderDraft.make(for: item, photoPath: photoPaths[item.captureId])
            let reminder = EKReminder(eventStore: store)
            reminder.url = draft.url
            reminder.calendar = try list(named: listKind == .shopping ? Self.shoppingListName : Self.listName)
            reminder.title = draft.title
            reminder.notes = draft.notes
            reminder.dueDateComponents = draft.dueDateComponents
            if let alarmDate = draft.alarmDate {
                reminder.addAlarm(EKAlarm(absoluteDate: alarmDate))
            }
            // `commit: false` batches the saves; `commit()` writes them all.
            try store.save(reminder, commit: false)
            var linkedItem = item
            linkedItem.ekReminderId = reminder.calendarItemIdentifier
            linked.append(linkedItem)
        }
        try store.commit()
        return linked
    }

    /// Copies changed titles, notes and dates onto existing reminders, e.g.
    /// after the user answered a question about the item.
    func update(_ items: [Item], photoPaths: [UUID: String] = [:]) throws {
        guard access == .granted else { return }
        var changed = false
        for item in items {
            guard let reminder = reminder(for: item) else { continue }
            let draft = ReminderDraft.make(for: item, photoPath: photoPaths[item.captureId])
            reminder.title = draft.title
            reminder.url = draft.url
            reminder.notes = draft.notes
            reminder.dueDateComponents = draft.dueDateComponents
            reminder.alarms?.forEach { reminder.removeAlarm($0) }
            if let alarmDate = draft.alarmDate {
                reminder.addAlarm(EKAlarm(absoluteDate: alarmDate))
            }
            try store.save(reminder, commit: false)
            changed = true
        }
        if changed { try store.commit() }
    }

    /// Ticks (or unticks) the reminders of these items.
    func setCompleted(_ items: [Item], _ completed: Bool) throws {
        guard access == .granted else { return }
        var changed = false
        for item in items {
            guard let reminder = reminder(for: item), reminder.isCompleted != completed else { continue }
            reminder.isCompleted = completed
            try store.save(reminder, commit: false)
            changed = true
        }
        if changed { try store.commit() }
    }

    /// Deletes the reminders of these items (Undo, Clear everything).
    /// Returns how many were deleted.
    @discardableResult
    func remove(_ items: [Item]) throws -> Int {
        guard access == .granted else { return 0 }
        var removed = 0
        for item in items {
            guard let reminder = reminder(for: item) else { continue }
            try store.remove(reminder, commit: false)
            removed += 1
        }
        if removed > 0 { try store.commit() }
        return removed
    }

    /// Deletes Parchi's lists if nothing is left in them (reminders the user
    /// added by hand are never touched, and keep their list).
    func removeEmptyLists() async {
        guard access == .granted else { return }
        for name in [Self.listName, Self.shoppingListName] {
            guard let list = store.calendars(for: .reminder).first(where: { $0.title == name }) else { continue }
            let predicate = store.predicateForReminders(in: [list])
            let count = await withCheckedContinuation { continuation in
                store.fetchReminders(matching: predicate) { reminders in
                    continuation.resume(returning: reminders?.count ?? 0)
                }
            }
            if count == 0 {
                try? store.removeCalendar(list, commit: true)
            }
        }
    }

    /// The open items whose reminder was ticked off in the Reminders app.
    func itemsCompletedInReminders(_ items: [Item]) -> [Item] {
        guard access == .granted else { return [] }
        return items.filter { item in
            guard item.state == .open, let reminder = reminder(for: item) else { return false }
            // Another app may have changed it since we last looked.
            reminder.refresh()
            return reminder.isCompleted
        }
    }

    private func reminder(for item: Item) -> EKReminder? {
        guard let id = item.ekReminderId else { return nil }
        return store.calendarItem(withIdentifier: id) as? EKReminder
    }

    /// A Parchi list, created the first time in the same account as the
    /// user's default list (usually iCloud, so it reaches their iPhone).
    private func list(named name: String) throws -> EKCalendar {
        if let existing = store.calendars(for: .reminder).first(where: { $0.title == name }) {
            return existing
        }
        let list = EKCalendar(for: .reminder, eventStore: store)
        list.title = name
        guard let source = store.defaultCalendarForNewReminders()?.source
            ?? store.sources.first(where: { $0.sourceType == .local })
        else { throw SyncError.noAccount }
        list.source = source
        try store.saveCalendar(list, commit: true)
        return list
    }
}
