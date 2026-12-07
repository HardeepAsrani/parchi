import Foundation
import Testing
@testable import ParchiCore

/// An interpretation reply, as the AI would send it.
private func interpretation(items: [String] = [], completed: [String] = [], question: String? = nil) -> String {
    let itemJSON = items.map { title in
        """
        {"type": "shopping", "title": "\(title)", "details": null, "due": null, "remind_at": null,
         "entities": {"people": [], "phones": [], "emails": [], "urls": [], "places": [], "amounts": []},
         "needs_clarification": false, "zero_context": false, "clarification_question": null, "confidence": 0.9}
        """
    }.joined(separator: ",")
    let completedJSON = completed.map { "\"\($0)\"" }.joined(separator: ",")
    let questionJSON = question.map { "\"\($0)\"" } ?? "null"
    return """
    {"items": [\(itemJSON)], "completed_item_ids": [\(completedJSON)], "question": \(questionJSON), "question_could_be_note": false}
    """
}

@MainActor
private func makeProcessor(_ transport: StubTransport?) throws -> CaptureProcessor {
    let store = ParchiStore(container: try ParchiStore.makeContainer(inMemory: true))
    let ai = transport.map { ParchiAI(client: OpenAIClient(configuration: OpenAIConfiguration(apiKey: "test"), transport: $0)) }
    return CaptureProcessor(store: store, ai: ai)
}

@MainActor
@Suite struct CaptureProcessorTests {
    let now = at("2026-12-03T10:00")

    @Test func savesItemsAndMarksTheCaptureProcessed() async throws {
        let processor = try makeProcessor(.reply(interpretation(items: ["Milk", "Eggs"])))
        let outcome = try await processor.submit("buy milk and eggs", now: now, timeZone: london)

        guard case .processed(let result) = outcome else { Issue.record("Got \(outcome)"); return }
        #expect(result.added.map(\.title) == ["Milk", "Eggs"])
        #expect(result.confirmation == "Added 2 items ✓")
        #expect(try processor.store.openItems().map(\.title).sorted() == ["Eggs", "Milk"])
        #expect(try processor.store.capture(result.captureId)?.status == .processed)
        #expect(try processor.store.pendingCaptures().isEmpty)
    }

    @Test func keepsTheCaptureQueuedWithoutAnAPIKey() async throws {
        let processor = try makeProcessor(nil)
        let outcome = try await processor.submit("buy milk", now: now, timeZone: london)

        guard case .queued(let id, let reason) = outcome else { Issue.record("Got \(outcome)"); return }
        #expect(reason.contains("API key"))
        let pending = try processor.store.pendingCaptures()
        #expect(pending.map(\.id) == [id])
        #expect(pending.first?.rawText == "buy milk")
        #expect(try processor.store.items().isEmpty)
    }

    @Test func keepsTheCaptureQueuedWhenOffline() async throws {
        let processor = try makeProcessor(StubTransport(.failure(.notConnectedToInternet)))
        let outcome = try await processor.submit("buy milk", now: now, timeZone: london)
        guard case .queued = outcome else { Issue.record("Got \(outcome)"); return }
        #expect(try processor.store.pendingCaptures().count == 1)
    }

    @Test func processesQueuedCapturesLater() async throws {
        let processor = try makeProcessor(nil)
        _ = try await processor.submit("buy milk", now: now, timeZone: london)

        let transport = StubTransport.reply(interpretation(items: ["Milk"]))
        processor.ai = ParchiAI(client: OpenAIClient(configuration: OpenAIConfiguration(apiKey: "test"), transport: transport))
        let outcomes = try await processor.processPending()

        #expect(outcomes.count == 1)
        #expect(try processor.store.pendingCaptures().isEmpty)
        #expect(try processor.store.items().map(\.title) == ["Milk"])
        // The request still says when the user typed it, so "tomorrow" means
        // the day after the capture, not the day after the retry.
        let body = String(decoding: try #require(transport.requests.first?.httpBody), as: UTF8.self)
        #expect(body.contains("Thursday 2026-12-03T10:00"))
    }

    @Test func marksTheCaptureFailedWhenARetryWontHelp() async throws {
        let refusal = StubTransport(.response(status: 200, body: """
        {"status": "completed", "output": [{"type": "message", "content": [{"type": "refusal", "refusal": "No."}]}]}
        """))
        let processor = try makeProcessor(refusal)
        let outcome = try await processor.submit("something", now: now, timeZone: london)

        guard case .failed(let id, _) = outcome else { Issue.record("Got \(outcome)"); return }
        #expect(try processor.store.capture(id)?.status == .failed)
        #expect(try processor.store.pendingCaptures().isEmpty)
    }

    @Test func completesMatchingOpenItems() async throws {
        let processor = try makeProcessor(nil)
        let milk = makeItem(title: "Milk", type: .shopping)
        try processor.store.add([milk, makeItem(title: "Eggs", type: .shopping)])
        processor.ai = ParchiAI(client: OpenAIClient(
            configuration: OpenAIConfiguration(apiKey: "test"),
            transport: StubTransport.reply(interpretation(completed: [milk.id.uuidString]))
        ))

        let outcome = try await processor.submit("done milk", now: now, timeZone: london)
        guard case .processed(let result) = outcome else { Issue.record("Got \(outcome)"); return }
        #expect(result.confirmation == "Done: Milk ✓")
        #expect(try processor.store.openItems().map(\.title) == ["Eggs"])
        #expect(try processor.store.items().first { $0.id == milk.id }?.completedAt == now)
    }

    @Test func answersAQuestionFromSavedItems() async throws {
        let processor = try makeProcessor(nil)
        var plumber = makeItem(title: "Raj (plumber): 07700 900123", type: .contact)
        plumber.label = "Raj, plumber"
        try processor.store.add([plumber])
        processor.ai = ParchiAI(client: OpenAIClient(configuration: OpenAIConfiguration(apiKey: "test"), transport: StubTransport(sequence: [
            StubTransport.ok(interpretation(question: "What is the plumber's number?")),
            StubTransport.ok(#"{"answer": "07700 900123", "used_item_ids": ["\#(plumber.id.uuidString)"]}"#),
        ])))

        let outcome = try await processor.submit("plumber number?", now: now, timeZone: london)
        guard case .processed(let result) = outcome else { Issue.record("Got \(outcome)"); return }
        #expect(result.answer == "07700 900123")
        #expect(result.answerSources.map(\.id) == [plumber.id])
        #expect(result.confirmation == nil)
        #expect(!result.canUndo)
    }

    @Test func savesAQuestionAsANoteInstead() async throws {
        let processor = try makeProcessor(StubTransport(sequence: [
            StubTransport.ok(interpretation(question: "What is the wifi password?")),
            StubTransport.ok(#"{"answer": "You haven't saved a wifi password.", "used_item_ids": []}"#),
        ]))
        let outcome = try await processor.submit("wifi password is blue-otter-42", now: now, timeZone: london)
        guard case .processed(let result) = outcome else { Issue.record("Got \(outcome)"); return }
        #expect(try processor.store.items().isEmpty)

        let note = try #require(try processor.saveAsNote(result, now: now))
        #expect(note.type == .note)
        #expect(note.title == "wifi password is blue-otter-42")
        #expect(note.captureId == result.captureId)
        #expect(try processor.store.items() == [note])
    }

    @Test func aFailedAnswerDoesNotRequeueSavedItems() async throws {
        let processor = try makeProcessor(StubTransport(sequence: [
            StubTransport.ok(interpretation(items: ["Milk"], question: "What else?")),
            .failure(.timedOut),
        ]))
        let outcome = try await processor.submit("milk, and what else?", now: now, timeZone: london)

        guard case .processed(let result) = outcome else { Issue.record("Got \(outcome)"); return }
        #expect(result.answer?.hasPrefix("Couldn't answer that right now.") == true)
        #expect(try processor.store.pendingCaptures().isEmpty)
        #expect(try processor.store.items().count == 1)
    }

    @Test func undoRemovesAddedItemsAndReopensCompletedOnes() async throws {
        let processor = try makeProcessor(nil)
        let bread = makeItem(title: "Bread", type: .shopping)
        try processor.store.add([bread])
        processor.ai = ParchiAI(client: OpenAIClient(
            configuration: OpenAIConfiguration(apiKey: "test"),
            transport: StubTransport.reply(interpretation(items: ["Milk"], completed: [bread.id.uuidString]))
        ))

        let outcome = try await processor.submit("milk, got bread", now: now, timeZone: london)
        guard case .processed(let result) = outcome else { Issue.record("Got \(outcome)"); return }
        #expect(result.canUndo)

        try processor.undo(result, now: now)
        let items = try processor.store.items()
        #expect(items.map(\.title) == ["Bread"])
        #expect(items.first?.state == .open)
        #expect(items.first?.completedAt == nil)
        let capture = try #require(try processor.store.capture(result.captureId))
        #expect(capture.status == .undone)
        #expect(capture.rawText == "milk, got bread")
    }
}

@MainActor
@Suite struct AnswerQuestionTests {
    let now = at("2026-12-03T10:00")

    func bareNumber() -> Item {
        var item = makeItem(title: "07700 900123", type: .contact, needsClarification: true, zeroContext: true, timesAsked: 1)
        item.entities = Entities(phones: ["07700 900123"])
        return item
    }

    @Test func letsTheAIReSortTheItem() async throws {
        let relabel = #"{"type": "contact", "title": "Raj (plumber): 07700 900123", "label": "Raj, plumber", "details": null, "entities": {"people": ["Raj"], "phones": ["07700 900123"], "emails": [], "urls": [], "places": [], "amounts": []}}"#
        let processor = try makeProcessor(.reply(relabel))
        let item = bareNumber()
        try processor.store.add([item])

        let updated = try await processor.answerQuestion(item, reply: " raj plumber ", now: now)
        #expect(updated.title == "Raj (plumber): 07700 900123")
        #expect(updated.label == "Raj, plumber")
        #expect(!updated.needsClarification)
        #expect(try processor.store.items() == [updated])
        #expect(QuestionRules.pending(try processor.store.items()).isEmpty)
    }

    @Test func savesTheReplyAsALabelWhenTheAIIsUnavailable() async throws {
        for processor in [try makeProcessor(nil), try makeProcessor(StubTransport(.failure(.notConnectedToInternet)))] {
            let item = bareNumber()
            try processor.store.add([item])
            let updated = try await processor.answerQuestion(item, reply: "Raj, plumber", now: now)
            #expect(updated.title == "07700 900123")
            #expect(updated.label == "Raj, plumber")
            #expect(!updated.needsClarification)
            #expect(try processor.store.items().first?.label == "Raj, plumber")
        }
    }

    @Test func ignoresAnEmptyReply() async throws {
        let processor = try makeProcessor(nil)
        let item = bareNumber()
        try processor.store.add([item])
        #expect(try await processor.answerQuestion(item, reply: "   ", now: now) == item)
        #expect(try processor.store.items().first?.needsClarification == true)
    }
}

@MainActor
@Suite struct ParchiStoreTests {
    @Test func roundTripsEveryItemField() throws {
        let store = ParchiStore(container: try ParchiStore.makeContainer(inMemory: true))
        var item = makeItem(title: "Dentist", type: .reminder, due: "2026-12-08T15:00", remindAt: "2026-12-08T14:00",
                            needsClarification: true, zeroContext: true, timesAsked: 1, lastAskedAt: at("2026-12-03T09:00"))
        item.details = "Bring the form"
        item.entities = Entities(people: ["Dr Shah"], places: ["High St"])
        item.ekReminderId = "ek-1"
        item.confidence = 0.8
        try store.add([item])
        #expect(try store.items() == [item])

        item.state = .done
        item.completedAt = at("2026-12-08T16:00")
        try store.update([item])
        #expect(try store.items() == [item])
        #expect(try store.openItems().isEmpty)
    }
}
