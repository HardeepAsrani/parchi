import Foundation
import Testing
@testable import ParchiCore

@Suite struct ReminderDraftTests {
    @Test func leavesTheDateEmptyForAnUndatedItem() {
        let draft = ReminderDraft.make(for: makeItem(title: "Milk", type: .shopping))
        #expect(draft.title == "Milk")
        #expect(draft.dueDateComponents == nil)
        #expect(draft.alarmDate == nil)
    }

    @Test func makesAnAllDayReminderForADayOnlyDueDate() throws {
        let item = makeItem(title: "Renew car insurance", due: "2026-12-15", remindAt: "2026-12-13T09:00")
        let draft = ReminderDraft.make(for: item)
        #expect(draft.title == "Renew car insurance")
        #expect(draft.dueDateComponents == DateComponents(year: 2026, month: 12, day: 15))
        #expect(draft.alarmDate == at("2026-12-13T09:00"))
    }

    @Test func keepsTheTimeAndZoneOfATimedDueDate() throws {
        let draft = ReminderDraft.make(for: makeItem(title: "Dentist", due: "2026-12-08T15:00"))
        #expect(draft.dueDateComponents == DateComponents(timeZone: london, year: 2026, month: 12, day: 8, hour: 15, minute: 0))
        #expect(draft.alarmDate == nil)
    }

    @Test func usesTheReminderTimeWhenThereIsNoDueDate() throws {
        let draft = ReminderDraft.make(for: makeItem(title: "Call Mom", remindAt: "2026-12-04T18:00"))
        #expect(draft.dueDateComponents == DateComponents(timeZone: london, year: 2026, month: 12, day: 4, hour: 18, minute: 0))
        #expect(draft.alarmDate == at("2026-12-04T18:00"))
    }

    @Test func writesNotesWithDetailsContextAndContacts() throws {
        var item = makeItem(title: "Pay Raj", due: "2026-12-10")
        item.details = "For the boiler repair"
        item.label = "Raj, plumber"
        item.entities = Entities(phones: ["07700 900123"], urls: ["https://example.com/invoice"])
        let draft = ReminderDraft.make(for: item)
        #expect(draft.notes == "For the boiler repair\n\nContext: Raj, plumber\n\n07700 900123\nhttps://example.com/invoice\n\nAdded by Parchi")
    }

    @Test func doesNotRepeatANumberAlreadyInTheTitle() throws {
        var item = makeItem(title: "Call Raj: 07700 900123", due: "2026-12-10")
        item.entities = Entities(phones: ["07700 900123"])
        #expect(ReminderDraft.make(for: item).notes == "Added by Parchi")
    }

    @Test func linksThePhotoTheItemCameFrom() {
        let item = makeItem(title: "Pay parking ticket", due: "2026-12-15")
        #expect(ReminderDraft.make(for: item).url == nil)
        #expect(ReminderDraft.make(for: item, photoPath: "/tmp/ticket.png").url == URL(fileURLWithPath: "/tmp/ticket.png"))
    }
}
