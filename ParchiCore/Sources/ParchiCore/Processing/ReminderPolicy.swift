import Foundation

/// Which items go to Apple Reminders, and to which list. Set in Settings →
/// Reminders; it applies to new captures.
public struct ReminderPolicy: Codable, Equatable, Sendable {
    public enum List: Equatable, Sendable {
        /// The "Parchi" list.
        case main
        /// The "Parchi Shopping" list, to check in the shop.
        case shopping
    }

    /// Anything with a due date or a reminder time.
    public var scheduledItems: Bool
    /// Shopping items, dated or not, into their own list.
    public var shopping: Bool
    /// Tasks and reminders that have no date.
    public var undatedTasks: Bool
    /// Books, articles, films and shows to read or watch.
    public var readLater: Bool
    /// Events go to Apple Calendar instead of Reminders.
    public var eventsToCalendar: Bool

    public init(
        scheduledItems: Bool = true, shopping: Bool = false, undatedTasks: Bool = false, readLater: Bool = false,
        eventsToCalendar: Bool = true
    ) {
        self.eventsToCalendar = eventsToCalendar
        self.scheduledItems = scheduledItems
        self.shopping = shopping
        self.undatedTasks = undatedTasks
        self.readLater = readLater
    }

    /// Whether the item becomes an Apple Calendar event: an event with a
    /// date, when that's turned on.
    public func goesToCalendar(_ item: Item) -> Bool {
        eventsToCalendar && item.type == .event && item.dueDate != nil
    }

    /// Settings saved before `eventsToCalendar` existed decode with it on.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        scheduledItems = try container.decodeIfPresent(Bool.self, forKey: .scheduledItems) ?? true
        shopping = try container.decodeIfPresent(Bool.self, forKey: .shopping) ?? false
        undatedTasks = try container.decodeIfPresent(Bool.self, forKey: .undatedTasks) ?? false
        readLater = try container.decodeIfPresent(Bool.self, forKey: .readLater) ?? false
        eventsToCalendar = try container.decodeIfPresent(Bool.self, forKey: .eventsToCalendar) ?? true
    }

    /// The list this item belongs in, or nil to keep it in Parchi only.
    /// Notes, contacts and ideas are reference material, not to-dos, so they
    /// only go to Reminders when they have a date.
    public func list(for item: Item) -> List? {
        if goesToCalendar(item) { return nil }
        if item.type == .shopping && shopping { return .shopping }
        if item.isScheduled { return scheduledItems ? .main : nil }
        switch item.type {
        case .task, .reminder, .event: return undatedTasks ? .main : nil
        case .readLater: return readLater ? .main : nil
        case .shopping, .note, .contact, .idea, .unknown: return nil
        }
    }
}
