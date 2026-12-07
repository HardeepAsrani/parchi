import Foundation

/// The "don't nag" limits. All tunable.
public struct QuestionPolicy: Sendable {
    /// How many times one item is asked about before Parchi keeps its best
    /// guess and stops: asked once, ignored, asked again, ignored, done.
    public var maxAsksPerItem = 2
    /// Questions shown under the box per visit...
    public var perVisit = 1
    /// ...or this many when at least `manyPendingThreshold` are waiting.
    public var perVisitWhenMany = 2
    public var manyPendingThreshold = 3
    /// The minimum gap between "needs a label" notifications.
    public var notificationInterval: TimeInterval = 3 * 60 * 60
    /// Don't ask about the same item again within this time (e.g. it was just
    /// shown in the box, so don't also send a notification about it).
    public var reaskInterval: TimeInterval = 3 * 60 * 60
    /// "Later" means later: an item isn't asked about by notification until
    /// it's at least this old.
    public var minimumAgeBeforeNotifying: TimeInterval = 60 * 60
    /// Local hours when a question notification may be sent (09:00 to 20:59).
    public var notificationHours = 9..<21

    public init() {}
}

/// Decides which clarifying questions to ask, and when.
public enum QuestionRules {
    /// Items still waiting for an answer, newest first (the user is most
    /// likely to remember what they pasted recently).
    public static func pending(_ items: [Item], policy: QuestionPolicy = .init()) -> [Item] {
        items
            .filter { $0.state == .open && $0.needsClarification && $0.label == nil && $0.timesAsked < policy.maxAsksPerItem }
            .sorted { $0.createdAt > $1.createdAt }
    }

    /// The questions to show under the box on this visit: 1, or 2 when
    /// several are waiting. Items asked very recently are skipped.
    public static func forVisit(_ items: [Item], now: Date, policy: QuestionPolicy = .init()) -> [Item] {
        let waiting = pending(items, policy: policy)
        let limit = waiting.count >= policy.manyPendingThreshold ? policy.perVisitWhenMany : policy.perVisit
        return Array(waiting.filter { isDue($0, now: now, policy: policy) }.prefix(limit))
    }

    /// The zero-context items to group into one notification, or none when
    /// it isn't a good moment: a notification went out recently, it's outside
    /// the allowed hours, or the items were only just captured.
    public static func forNotification(
        _ items: [Item], lastNotificationAt: Date?, now: Date, timeZone: TimeZone, policy: QuestionPolicy = .init()
    ) -> [Item] {
        if let last = lastNotificationAt, now.timeIntervalSince(last) < policy.notificationInterval {
            return []
        }
        let hour = LocalDateTime.gregorian(in: timeZone).component(.hour, from: now)
        guard policy.notificationHours.contains(hour) else { return [] }
        return pending(items, policy: policy).filter {
            $0.zeroContext
                && isDue($0, now: now, policy: policy)
                && now.timeIntervalSince($0.createdAt) >= policy.minimumAgeBeforeNotifying
        }
    }

    /// For the demo: the questions to send right now, ignoring the timing
    /// limits. Zero-context items first; any waiting question otherwise.
    public static func forNotificationNow(_ items: [Item], policy: QuestionPolicy = .init()) -> [Item] {
        let waiting = pending(items, policy: policy)
        let bare = waiting.filter(\.zeroContext)
        return bare.isEmpty ? waiting : bare
    }

    /// For the demo: makes every unanswered question askable again, as if it
    /// had never been asked.
    public static func resetAsked(_ items: [Item]) -> [Item] {
        items
            .filter { $0.state == .open && $0.needsClarification && $0.label == nil && ($0.timesAsked > 0 || $0.lastAskedAt != nil) }
            .map { item in
                var reset = item
                reset.timesAsked = 0
                reset.lastAskedAt = nil
                return reset
            }
    }

    /// Records that a question was shown. Call it for every item shown in the
    /// box or included in a notification.
    public static func markAsked(_ item: Item, now: Date) -> Item {
        var updated = item
        updated.timesAsked += 1
        updated.lastAskedAt = now
        return updated
    }

    /// The notification text for a group of items.
    public static func notificationText(for items: [Item]) -> (title: String, body: String)? {
        guard let first = items.first else { return nil }
        if items.count == 1 {
            return ("Quick one", first.clarificationQuestion ?? "What's “\(first.title)”?")
        }
        let titles = items.prefix(3).map { "“\($0.title)”" }.joined(separator: ", ")
        let more = items.count > 3 ? " and \(items.count - 3) more" : ""
        return ("\(items.count) things need a label", "\(titles)\(more). Reply with what they are.")
    }

    private static func isDue(_ item: Item, now: Date, policy: QuestionPolicy) -> Bool {
        guard let last = item.lastAskedAt else { return true }
        return now.timeIntervalSince(last) >= policy.reaskInterval
    }
}
