import Foundation
import Testing
@testable import ParchiCore

@Suite struct OverviewTests {
    let now = at("2026-12-03T10:00")

    @Test func ordersOverdueThenSoonestThenNewestUndated() {
        let items = [
            makeItem(title: "Undated old", createdAt: at("2026-11-01T09:00")),
            makeItem(title: "Next week", due: "2026-12-10"),
            makeItem(title: "Done", due: "2026-12-04", state: .done),
            makeItem(title: "Yesterday", due: "2026-12-02"),
            makeItem(title: "Undated new", createdAt: at("2026-12-02T09:00")),
            makeItem(title: "Today 3pm", due: "2026-12-03T15:00"),
            makeItem(title: "Nudge tomorrow", remindAt: "2026-12-04T18:00"),
            makeItem(title: "Archived", state: .archived),
        ]
        let entries = Overview.entries(items, now: now, timeZone: london)
        #expect(entries.map(\.item.title) == ["Yesterday", "Today 3pm", "Nudge tomorrow", "Next week", "Undated new", "Undated old"])
        #expect(entries.map(\.isOverdue) == [true, false, false, false, false, false])
    }

    @Test func treatsTodayAllDayAsNotOverdueButAPassedTimeAsOverdue() {
        let entries = Overview.entries([
            makeItem(title: "Today", due: "2026-12-03"),
            makeItem(title: "This morning", due: "2026-12-03T08:00"),
        ], now: now, timeZone: london)
        #expect(entries.map(\.item.title) == ["This morning", "Today"])
        #expect(entries.map(\.isOverdue) == [true, false])
    }
}
