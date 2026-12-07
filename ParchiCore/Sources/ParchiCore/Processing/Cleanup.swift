import Foundation

/// Keeps Parchi tidy without the user managing it: no duplicates, and
/// stale items get one gentle check, then move quietly to the archive. Nothing
/// is ever deleted, and archived items still answer questions.
public enum Cleanup {
    /// An undated item untouched this long gets a "still want this?" check.
    public static let staleAfter: TimeInterval = 14 * 24 * 60 * 60
    /// After the check is ignored this long, the item is archived.
    public static let archiveAfterNudge: TimeInterval = 7 * 24 * 60 * 60

    // MARK: - Duplicates

    /// Drops new items that repeat an open item (or each other): "milk"
    /// captured twice is one item. Returns what to add, and the existing items
    /// that were repeated.
    public static func removeDuplicates(_ new: [Item], openItems: [Item]) -> (added: [Item], alreadySaved: [Item]) {
        var seen: [String: Item] = [:]
        for item in openItems where item.state == .open {
            seen[key(item)] = item
        }
        var added: [Item] = []
        var repeated: [Item] = []
        for item in new {
            if let existing = seen[key(item)] {
                if !repeated.contains(where: { $0.id == existing.id }) && openItems.contains(where: { $0.id == existing.id }) {
                    repeated.append(existing)
                }
            } else {
                seen[key(item)] = item
                added.append(item)
            }
        }
        return (added, repeated)
    }

    /// Same type and same words, ignoring case, punctuation and a plural "s".
    static func key(_ item: Item) -> String {
        let words = item.title.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .map { $0.count > 3 && $0.hasSuffix("s") && !$0.hasSuffix("ss") ? String($0.dropLast()) : $0 }
        return item.type.rawValue + ":" + words.joined(separator: " ")
    }

    // MARK: - Stale items

    /// Kinds of item that go stale. Notes and contacts are reference, kept
    /// as long as they're useful; dated items have Reminders to chase them.
    public static let staleTypes: Set<ItemType> = [.task, .shopping, .idea, .readLater, .unknown]

    public static func isStale(_ item: Item, now: Date) -> Bool {
        item.state == .open
            && item.dueDate == nil && item.remindAt == nil
            && staleTypes.contains(item.type)
            && item.staleNudgedAt == nil
            && now.timeIntervalSince(item.updatedAt) >= staleAfter
    }

    /// The one item to check on this visit: the longest untouched.
    public static func toNudge(_ items: [Item], now: Date) -> Item? {
        items.filter { isStale($0, now: now) }.min { $0.updatedAt < $1.updatedAt }
    }

    /// Items checked on and then ignored long enough to archive. With
    /// `ignoringWait` (the demo), the 7-day wait is skipped.
    public static func toArchive(_ items: [Item], now: Date, ignoringWait: Bool = false) -> [Item] {
        items.filter { item in
            guard item.state == .open, let nudged = item.staleNudgedAt else { return false }
            // Touched since the check (kept, edited): not ignored.
            guard item.updatedAt <= nudged else { return false }
            return ignoringWait || now.timeIntervalSince(nudged) >= archiveAfterNudge
        }
    }

    /// "Still want to read “Project Hail Mary”?"
    public static func nudgeQuestion(for item: Item) -> String {
        switch item.type {
        case .readLater: "Still want to read or watch “\(item.title)”?"
        case .shopping: "Still need “\(item.title)”?"
        case .idea: "Still want to keep the idea “\(item.title)”?"
        default: "Still want to do “\(item.title)”?"
        }
    }

    public static func markNudged(_ item: Item, now: Date) -> Item {
        var updated = item
        updated.staleNudgedAt = now
        // Leave `updatedAt` alone: it shows whether the user touched it since.
        return updated
    }

    /// The user answered "keep": it counts as fresh again.
    public static func keep(_ item: Item, now: Date) -> Item {
        var updated = item
        updated.staleNudgedAt = nil
        updated.updatedAt = now
        return updated
    }

    public static func archive(_ item: Item, now: Date) -> Item {
        var updated = item
        updated.state = .archived
        updated.updatedAt = now
        return updated
    }
}
