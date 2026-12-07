import Foundation
import Testing
@testable import ParchiCore

@Suite struct EventTests {
    let now = at("2026-12-01T10:00")

    func event(due: String, end: String? = nil, remindAt: String? = nil) -> Item {
        var item = makeItem(title: "Movie", type: .event, due: due, remindAt: remindAt)
        item.endDate = end.map { at($0) }
        item.entities = Entities(places: ["Odeon Leicester Square"])
        return item
    }

    @Test func makesATimedEventLastingAnHourByDefault() throws {
        let draft = try #require(EventDraft.make(for: event(due: "2026-12-03T17:00", remindAt: "2026-12-03T16:00")))
        #expect(draft.start == at("2026-12-03T17:00"))
        #expect(draft.end == at("2026-12-03T18:00"))
        #expect(!draft.isAllDay)
        #expect(draft.location == "Odeon Leicester Square")
        #expect(draft.alarmDate == at("2026-12-03T16:00"))
        #expect(draft.notes?.hasSuffix("Added by Parchi") == true)
    }

    @Test func usesTheGivenEnd() throws {
        let draft = try #require(EventDraft.make(for: event(due: "2026-12-03T14:00", end: "2026-12-03T16:30")))
        #expect(draft.end == at("2026-12-03T16:30"))
    }

    @Test func makesAnAllDayEventForADayOnlyDate() throws {
        let draft = try #require(EventDraft.make(for: event(due: "2026-12-03")))
        #expect(draft.isAllDay)
        #expect(draft.start == at("2026-12-03T00:00"))
    }

    @Test func ignoresAnAlertAfterTheStartAndNonEvents() {
        #expect(EventDraft.make(for: event(due: "2026-12-03T17:00", remindAt: "2026-12-03T18:00"))?.alarmDate == nil)
        #expect(EventDraft.make(for: makeItem(title: "Call mom", type: .reminder, due: "2026-12-03T17:00")) == nil)
        #expect(EventDraft.make(for: makeItem(title: "Movie sometime", type: .event)) == nil)
        #expect(EventDraft.make(for: event(due: "2026-12-03T17:00"), photoPath: "/tmp/p.png")?.url == URL(fileURLWithPath: "/tmp/p.png"))
    }

    @Test func buildsEventsWithAValidEnd() {
        let base = AIItem(type: .event, title: "Movie", due: "2026-12-03T17:00", end: "2026-12-03T19:30")
        #expect(ItemBuilder.makeItem(from: base, captureId: UUID(), now: now, timeZone: london)?.endDate == at("2026-12-03T19:30"))
        var backwards = base
        backwards.end = "2026-12-03T16:00"
        #expect(ItemBuilder.makeItem(from: backwards, captureId: UUID(), now: now, timeZone: london)?.endDate == nil)
        var notEvent = base
        notEvent.type = .reminder
        #expect(ItemBuilder.makeItem(from: notEvent, captureId: UUID(), now: now, timeZone: london)?.endDate == nil)
    }

    @Test func sendsEventsToCalendarNotReminders() {
        let movie = event(due: "2026-12-03T17:00")
        #expect(ReminderPolicy().goesToCalendar(movie))
        #expect(ReminderPolicy().list(for: movie) == nil)
        let off = ReminderPolicy(eventsToCalendar: false)
        #expect(!off.goesToCalendar(movie))
        #expect(off.list(for: movie) == .main)
        #expect(!ReminderPolicy().goesToCalendar(makeItem(title: "Movie sometime", type: .event)))
    }

    @Test func oldSettingsTurnCalendarOn() throws {
        let old = #"{"scheduledItems": true, "shopping": true, "undatedTasks": false, "readLater": false}"#
        let policy = try JSONDecoder().decode(ReminderPolicy.self, from: Data(old.utf8))
        #expect(policy.eventsToCalendar && policy.shopping)
    }

    @Test func dropsFinishedEventsFromTheOverview() {
        let items = [
            event(due: "2026-12-01T08:00"),                          // ended 09:00
            event(due: "2026-12-01T09:30"),                          // still on until 10:30
            event(due: "2026-11-30"),                                // yesterday, all day
            makeItem(title: "Late task", due: "2026-11-30"),         // overdue, stays
        ]
        let entries = Overview.entries(items, now: now, timeZone: london)
        #expect(entries.map(\.item.title) == ["Late task", "Movie"])
        #expect(entries.map(\.isOverdue) == [true, false])
    }

    @Test func countsTodaysEventsInTheDigestButNeverAsOverdue() throws {
        let morning = at("2026-12-01T08:00")
        let items = [event(due: "2026-12-01T07:00"), event(due: "2026-12-01T19:00"), event(due: "2026-11-30T19:00")]
        let digest = try #require(Digest.build(items: items, now: morning, timeZone: london))
        #expect(digest.overdue.isEmpty)
        #expect(digest.today.map(\.dueDate) == [at("2026-12-01T07:00"), at("2026-12-01T19:00")])
    }

    @MainActor
    @Test func storesEventFieldsAndDeletesEverything() throws {
        let store = ParchiStore(container: try ParchiStore.makeContainer(inMemory: true))
        var movie = event(due: "2026-12-03T17:00", end: "2026-12-03T19:00")
        movie.ekEventId = "ev-1"
        try store.add([movie])
        try store.add(Capture(createdAt: now, source: .text, rawText: "movie", timeZone: "Europe/London"))
        #expect(try store.items() == [movie])

        try store.deleteAll()
        #expect(try store.items().isEmpty)
        #expect(try store.pendingCaptures().isEmpty)
    }
}
