import Foundation

/// The open items shown in the box, in a useful order: overdue first, then
/// what's coming up soonest, then undated items with the newest first.
public enum Overview {
    public struct Entry: Identifiable, Equatable, Sendable {
        public var item: Item
        public var isOverdue: Bool
        public var id: UUID { item.id }
    }

    public static func entries(_ items: [Item], now: Date, timeZone: TimeZone) -> [Entry] {
        let startOfToday = LocalDateTime.gregorian(in: timeZone).startOfDay(for: now)
        // An event that has finished is over, not overdue.
        let open = items.filter { $0.state == .open && !hasEnded($0, now: now) }.map { item in
            Entry(item: item, isOverdue: isOverdue(item, now: now, startOfToday: startOfToday))
        }

        return open.sorted { a, b in
            if a.isOverdue != b.isOverdue { return a.isOverdue }
            switch (when(a.item), when(b.item)) {
            case let (x?, y?): return x == y ? a.item.createdAt > b.item.createdAt : x < y
            case (.some, nil): return true
            case (nil, .some): return false
            case (nil, nil): return a.item.createdAt > b.item.createdAt
            }
        }
    }

    /// Same rule as the digest: all-day items are overdue once their day has
    /// passed, timed ones once their time has.
    static func isOverdue(_ item: Item, now: Date, startOfToday: Date) -> Bool {
        // An event can't be late: it's on, upcoming, or over (and hidden).
        if item.type == .event { return false }
        if let due = item.dueDate {
            return item.dueHasTime ? due < now : due < startOfToday
        }
        if let remind = item.remindAt {
            return remind < now
        }
        return false
    }

    /// A timed event is over an hour after it starts (or at its end); an
    /// all-day one at the end of its day.
    static func hasEnded(_ item: Item, now: Date) -> Bool {
        guard item.type == .event, let start = item.dueDate else { return false }
        let end = item.endDate ?? start.addingTimeInterval(item.dueHasTime ? 3600 : 86_400)
        return end < now
    }

    private static func when(_ item: Item) -> Date? {
        item.dueDate ?? item.remindAt
    }
}
