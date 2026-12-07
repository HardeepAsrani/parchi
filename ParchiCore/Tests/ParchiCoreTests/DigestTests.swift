import Foundation
import Testing
@testable import ParchiCore

@Suite struct DigestTests {
    let morning = at("2026-12-03T08:00")

    @Test func sendsNothingWhenThereIsNothingToReport() {
        let items = [makeItem(title: "Milk", type: .shopping), makeItem(title: "Later", due: "2026-12-10")]
        #expect(Digest.build(items: items, now: morning, timeZone: london) == nil)
    }

    @Test func sortsTodayAndOverdue() throws {
        let items = [
            makeItem(title: "All-day today", due: "2026-12-03"),
            makeItem(title: "Timed today", due: "2026-12-03T15:00"),
            makeItem(title: "Reminder today, no due date", remindAt: "2026-12-03T18:00"),
            makeItem(title: "Earlier this morning", due: "2026-12-03T07:00"),
            makeItem(title: "Yesterday", due: "2026-12-02"),
            makeItem(title: "Tomorrow", due: "2026-12-04"),
            makeItem(title: "Done today", due: "2026-12-03", state: .done),
        ]
        let digest = try #require(Digest.build(items: items, now: morning, timeZone: london))
        #expect(digest.today.map(\.title) == ["All-day today", "Timed today", "Reminder today, no due date"])
        #expect(digest.overdue.map(\.title) == ["Yesterday", "Earlier this morning"])
        #expect(digest.questionCount == 0)
        #expect(digest.summary == "3 things today, 2 overdue.")
    }

    @Test func countsPendingQuestions() throws {
        let digest = try #require(Digest.build(items: [makeItem(title: "x", needsClarification: true)], now: morning, timeZone: london))
        #expect(digest.summary == "1 quick question.")
    }

    @Test func usesSingularWords() throws {
        let items = [
            makeItem(title: "a", due: "2026-12-03"),
            makeItem(title: "b", due: "2026-12-01"),
            makeItem(title: "c", needsClarification: true),
            makeItem(title: "d", needsClarification: true),
        ]
        let digest = try #require(Digest.build(items: items, now: morning, timeZone: london))
        #expect(digest.summary == "1 thing today, 1 overdue, 2 quick questions.")
    }
}

@Suite struct DigestScheduleTests {
    func due(_ now: String, last: String? = nil, enabled: Bool = true) -> Bool {
        DigestSchedule.isDue(now: at(now), hour: 8, minute: 0, lastSentDay: last, enabled: enabled, timeZone: london)
    }

    @Test func sendsOnceADayAtOrAfterTheTime() {
        #expect(!due("2026-12-03T07:59"))
        #expect(due("2026-12-03T08:00"))
        #expect(due("2026-12-03T13:30"))
        #expect(!due("2026-12-03T13:30", last: "2026-12-03"))
        #expect(due("2026-12-04T08:05", last: "2026-12-03"))
    }

    @Test func staysQuietWhenTurnedOff() {
        #expect(!due("2026-12-03T09:00", enabled: false))
    }

    @Test func usesTheUsersDay() {
        #expect(DigestSchedule.dayKey(at("2026-12-03T23:30"), timeZone: london) == "2026-12-03")
        #expect(DigestSchedule.dayKey(at("2026-12-03T23:30"), timeZone: TimeZone(identifier: "Asia/Kolkata")!) == "2026-12-04")
    }

    @Test func writesTheNotification() {
        let digest = Digest(today: [makeItem(title: "Dentist"), makeItem(title: "Call Mom")],
                            overdue: [makeItem(title: "Parking ticket")], questionCount: 1)
        let text = DigestSchedule.notificationText(for: digest)
        #expect(text.title == "Good morning")
        #expect(text.body == "2 things today, 1 overdue, 1 quick question. Parking ticket, Dentist, Call Mom")
    }
}
