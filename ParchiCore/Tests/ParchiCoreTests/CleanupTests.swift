import Foundation
import Testing
@testable import ParchiCore

@Suite struct DuplicateTests {
    @Test func dropsRepeatsOfOpenItems() {
        let milk = makeItem(title: "Milk", type: .shopping)
        let new = [makeItem(title: "milk.", type: .shopping), makeItem(title: "Eggs", type: .shopping)]
        let (added, already) = Cleanup.removeDuplicates(new, openItems: [milk])
        #expect(added.map(\.title) == ["Eggs"])
        #expect(already.map(\.id) == [milk.id])
    }

    @Test func dropsRepeatsWithinOneCaptureAndIgnoresPlurals() {
        let new = [makeItem(title: "Eggs", type: .shopping), makeItem(title: "egg", type: .shopping)]
        #expect(Cleanup.removeDuplicates(new, openItems: []).added.map(\.title) == ["Eggs"])
    }

    @Test func keepsDifferentTypesAndDoneItems() {
        let doneMilk = makeItem(title: "Milk", type: .shopping, state: .done)
        let new = [makeItem(title: "Milk", type: .shopping), makeItem(title: "Milk", type: .note)]
        let (added, already) = Cleanup.removeDuplicates(new, openItems: [doneMilk])
        #expect(added.count == 2)
        #expect(already.isEmpty)
    }

    @MainActor
    @Test func theProcessorSaysItsAlreadyThere() async throws {
        let store = ParchiStore(container: try ParchiStore.makeContainer(inMemory: true))
        let milk = makeItem(title: "Milk", type: .shopping)
        try store.add([milk])
        let reply = #"{"items": [{"type": "shopping", "title": "Milk", "details": null, "due": null, "remind_at": null, "entities": {"people": [], "phones": [], "emails": [], "urls": [], "places": [], "amounts": []}, "needs_clarification": false, "zero_context": false, "clarification_question": null, "confidence": 1, "communication": false, "wants_lookup": false}], "completed_item_ids": [], "question": null, "question_could_be_note": false}"#
        let processor = CaptureProcessor(store: store, ai: ParchiAI(client: OpenAIClient(configuration: OpenAIConfiguration(apiKey: "k"), transport: StubTransport.reply(reply))))
        guard case .processed(let result) = try await processor.submit("milk", now: at("2026-12-03T10:00"), timeZone: london) else { Issue.record("not processed"); return }
        #expect(result.added.isEmpty)
        #expect(result.confirmation == "Already on your list: Milk ✓")
        #expect(try store.items().count == 1)
    }
}

@Suite struct StaleTests {
    let now = at("2026-12-20T10:00")

    func old(_ title: String, _ type: ItemType = .readLater, days: Double = 15, due: String? = nil) -> Item {
        var item = makeItem(title: title, type: type, due: due)
        item.updatedAt = now.addingTimeInterval(-days * 86_400)
        return item
    }

    @Test func findsTheLongestUntouchedUndatedItem() {
        let items = [old("Book A", days: 15), old("Book B", days: 30), old("Fresh", days: 2),
                     old("Dated", .task, days: 40, due: "2026-12-01"), old("Wifi code", .note, days: 90),
                     old("Raj", .contact, days: 90)]
        #expect(Cleanup.toNudge(items, now: now)?.title == "Book B")
        #expect(Cleanup.nudgeQuestion(for: items[1]) == "Still want to read or watch “Book B”?")
    }

    @Test func checksOnlyOnceThenArchivesAfterAWeek() {
        var item = Cleanup.markNudged(old("Book"), now: now)
        #expect(Cleanup.toNudge([item], now: now) == nil)
        #expect(Cleanup.toArchive([item], now: now.addingTimeInterval(6 * 86_400)).isEmpty)
        #expect(Cleanup.toArchive([item], now: now.addingTimeInterval(7 * 86_400)).count == 1)
        #expect(Cleanup.toArchive([item], now: now, ignoringWait: true).count == 1)

        item = Cleanup.archive(item, now: now)
        #expect(item.state == .archived)
        #expect(Cleanup.toArchive([item], now: now.addingTimeInterval(30 * 86_400)).isEmpty)
    }

    @Test func keepingMakesItFreshAgain() {
        let kept = Cleanup.keep(Cleanup.markNudged(old("Book"), now: now), now: now)
        #expect(kept.staleNudgedAt == nil)
        #expect(Cleanup.toNudge([kept], now: now.addingTimeInterval(13 * 86_400)) == nil)
        #expect(Cleanup.toArchive([kept], now: now.addingTimeInterval(30 * 86_400)).isEmpty)
    }

    @Test func touchingAnItemAfterTheCheckSavesIt() {
        var item = Cleanup.markNudged(old("Book"), now: now)
        item.updatedAt = now.addingTimeInterval(60)
        #expect(Cleanup.toArchive([item], now: now.addingTimeInterval(30 * 86_400)).isEmpty)
    }

    @MainActor
    @Test func storesTheCheckDate() throws {
        let item = Cleanup.markNudged(old("Book"), now: now)
        let store = ParchiStore(container: try ParchiStore.makeContainer(inMemory: true))
        try store.add([item])
        #expect(try store.items().first?.staleNudgedAt == now)
    }
}
