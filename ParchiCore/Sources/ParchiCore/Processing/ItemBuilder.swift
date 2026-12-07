import Foundation

/// Turns the AI's interpretation into saved items, checking its output on the
/// way: unreadable dates are dropped, reminders in the past are dropped, and
/// completed ids must belong to items that are actually open.
public enum ItemBuilder {
    /// A reminder this far in the past is treated as a mistake and dropped.
    /// A small allowance covers "remind me now".
    static let pastReminderTolerance: TimeInterval = 5 * 60

    public static func makeItems(
        from interpretation: Interpretation,
        captureId: UUID,
        now: Date,
        timeZone: TimeZone
    ) -> [Item] {
        interpretation.items.compactMap { makeItem(from: $0, captureId: captureId, now: now, timeZone: timeZone) }
    }

    static func makeItem(from ai: AIItem, captureId: UUID, now: Date, timeZone: TimeZone) -> Item? {
        let title = ai.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }

        let due = ai.due.flatMap { LocalDateTime.parse($0, in: timeZone) }
        // An end only makes sense for a timed event, and after it starts.
        var end = ai.end.flatMap { LocalDateTime.parse($0, in: timeZone) }?.date
        if ai.type != .event || due?.hasTime != true || (end ?? .distantFuture) <= (due?.date ?? .distantPast) {
            end = nil
        }
        var remindAt = ai.remindAt.flatMap { LocalDateTime.parse($0, in: timeZone) }?.date
        if let reminder = remindAt, reminder < now.addingTimeInterval(-pastReminderTolerance) {
            remindAt = nil
        }

        var question = ai.clarificationQuestion?.trimmingCharacters(in: .whitespacesAndNewlines)
        if question?.isEmpty == true { question = nil }
        if ai.needsClarification && question == nil {
            question = "What's this about: “\(title)”?"
        }

        return Item(
            captureId: captureId,
            createdAt: now,
            type: ai.type,
            title: title,
            details: nonEmpty(ai.details),
            dueDate: due?.date,
            dueHasTime: due?.hasTime ?? false,
            remindAt: remindAt,
            timeZone: timeZone.identifier,
            entities: ai.entities,
            needsClarification: ai.needsClarification,
            zeroContext: ai.needsClarification && ai.zeroContext,
            clarificationQuestion: ai.needsClarification ? question : nil,
            confidence: min(max(ai.confidence, 0), 1),
            // A lookup was asked for explicitly, so it wins over a draft.
            enrichment: ai.wantsLookup == true ? Enrichment(kind: .lookup)
                : ai.communication == true ? Enrichment(kind: .draft) : nil,
            endDate: end
        )
    }

    /// The open items the AI said are done. Ids that don't match an open item
    /// (made up, mistyped, or already done) are ignored.
    public static func completedItems(ids: [String], openItems: [Item]) -> [Item] {
        let wanted = Set(ids.compactMap { UUID(uuidString: $0.trimmingCharacters(in: .whitespaces)) })
        return openItems.filter { $0.state == .open && wanted.contains($0.id) }
    }

    /// Applies the user's reply to a clarifying question.
    public static func apply(_ relabel: Relabel, to item: Item, now: Date) -> Item {
        var updated = item
        let title = relabel.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !title.isEmpty { updated.title = title }
        updated.type = relabel.type
        updated.label = nonEmpty(relabel.label)
        updated.details = nonEmpty(relabel.details) ?? item.details
        updated.entities = merge(item.entities, relabel.entities)
        updated.needsClarification = false
        updated.zeroContext = false
        updated.clarificationQuestion = nil
        updated.updatedAt = now
        return updated
    }

    static func merge(_ a: Entities, _ b: Entities) -> Entities {
        func union(_ x: [String], _ y: [String]) -> [String] {
            var seen = Set<String>()
            return (x + y).filter { seen.insert($0.lowercased()).inserted }
        }
        return Entities(
            people: union(a.people, b.people), phones: union(a.phones, b.phones),
            emails: union(a.emails, b.emails), urls: union(a.urls, b.urls),
            places: union(a.places, b.places), amounts: union(a.amounts, b.amounts)
        )
    }

    private static func nonEmpty(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }
}
