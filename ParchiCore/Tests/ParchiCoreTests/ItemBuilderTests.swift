import Foundation
import Testing
@testable import ParchiCore

@Suite struct ItemBuilderTests {
    let now = at("2026-12-03T10:15")

    func build(_ ai: AIItem) -> Item? {
        ItemBuilder.makeItem(from: ai, captureId: UUID(), now: now, timeZone: london)
    }

    @Test func resolvesDatesInTheUsersTimeZone() throws {
        let item = try #require(build(AIItem(type: .task, title: "Renew car insurance", due: "2026-12-15", remindAt: "2026-12-13T09:00")))
        #expect(item.dueDate == at("2026-12-15T00:00"))
        #expect(item.dueHasTime == false)
        #expect(item.remindAt == at("2026-12-13T09:00"))
        #expect(item.timeZone == "Europe/London")
        #expect(item.isScheduled)
    }

    @Test func keepsTimedDueDates() throws {
        let item = try #require(build(AIItem(type: .reminder, title: "Dentist", due: "2026-12-08T15:00")))
        #expect(item.dueHasTime)
        #expect(item.dueDate == at("2026-12-08T15:00"))
    }

    @Test func dropsUnreadableDates() throws {
        let item = try #require(build(AIItem(type: .task, title: "Thing", due: "next week", remindAt: "soon")))
        #expect(item.dueDate == nil)
        #expect(item.remindAt == nil)
        #expect(!item.isScheduled)
    }

    @Test func dropsRemindersInThePast() throws {
        let item = try #require(build(AIItem(type: .task, title: "Thing", remindAt: "2026-12-02T09:00")))
        #expect(item.remindAt == nil)
    }

    @Test func keepsAReminderForRightNow() throws {
        let item = try #require(build(AIItem(type: .task, title: "Thing", remindAt: "2026-12-03T10:12")))
        #expect(item.remindAt == at("2026-12-03T10:12"))
    }

    @Test func skipsItemsWithoutATitle() {
        #expect(build(AIItem(type: .note, title: "   ")) == nil)
    }

    @Test func trimsTextAndClampsConfidence() throws {
        let item = try #require(build(AIItem(type: .note, title: " Wifi code ", details: "  ", confidence: 1.7)))
        #expect(item.title == "Wifi code")
        #expect(item.details == nil)
        #expect(item.confidence == 1)
        #expect(build(AIItem(type: .note, title: "x", confidence: -2))?.confidence == 0)
    }

    @Test func writesAQuestionWhenTheAIForgot() throws {
        let item = try #require(build(AIItem(type: .contact, title: "07700 900123", needsClarification: true, zeroContext: true, clarificationQuestion: " ")))
        #expect(item.clarificationQuestion == "What's this about: “07700 900123”?")
        #expect(item.zeroContext)
    }

    @Test func ignoresQuestionFieldsWhenNoClarificationIsNeeded() throws {
        let item = try #require(build(AIItem(type: .shopping, title: "Milk", zeroContext: true, clarificationQuestion: "Which milk?")))
        #expect(!item.needsClarification)
        #expect(!item.zeroContext)
        #expect(item.clarificationQuestion == nil)
    }

    @Test func buildsEveryItemOfAnInterpretation() {
        let interpretation = Interpretation(items: [
            AIItem(type: .task, title: "Call Mom about Sunday"),
            AIItem(type: .shopping, title: ""),
            AIItem(type: .shopping, title: "Milk"),
        ])
        let captureId = UUID()
        let items = ItemBuilder.makeItems(from: interpretation, captureId: captureId, now: now, timeZone: london)
        #expect(items.map(\.title) == ["Call Mom about Sunday", "Milk"])
        #expect(items.allSatisfy { $0.captureId == captureId && $0.createdAt == now })
    }

    @Test func completesOnlyOpenItemsItWasGiven() {
        let milk = makeItem(title: "Milk")
        let eggs = makeItem(title: "Eggs")
        let done = makeItem(title: "Bread", state: .done)
        let ids = [milk.id.uuidString.lowercased(), done.id.uuidString, UUID().uuidString, "not-an-id"]
        let completed = ItemBuilder.completedItems(ids: ids, openItems: [milk, eggs, done])
        #expect(completed.map(\.title) == ["Milk"])
    }

    @Test func appliesAReplyToAQuestion() {
        var item = makeItem(title: "07700 900123", type: .contact, needsClarification: true, zeroContext: true)
        item.entities = Entities(phones: ["07700 900123"])
        let later = at("2026-12-04T08:00")
        let relabel = Relabel(type: .contact, title: "Raj (plumber): 07700 900123", label: "Raj, plumber", details: nil,
                              entities: Entities(people: ["Raj"], phones: ["07700 900123"]))

        let updated = ItemBuilder.apply(relabel, to: item, now: later)
        #expect(updated.title == "Raj (plumber): 07700 900123")
        #expect(updated.label == "Raj, plumber")
        #expect(updated.entities == Entities(people: ["Raj"], phones: ["07700 900123"]))
        #expect(!updated.needsClarification && !updated.zeroContext && updated.clarificationQuestion == nil)
        #expect(updated.updatedAt == later)
        #expect(updated.id == item.id)
    }

    @Test func keepsTheOldTitleAndDetailsIfTheReplyLeavesThemEmpty() {
        var item = makeItem(title: "XJ-42", type: .unknown, needsClarification: true)
        item.details = "From the garage"
        let updated = ItemBuilder.apply(Relabel(type: .note, title: " ", label: "Car part", details: nil, entities: .empty), to: item, now: item.createdAt)
        #expect(updated.title == "XJ-42")
        #expect(updated.details == "From the garage")
        #expect(updated.type == .note)
    }
}
