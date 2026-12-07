import Foundation
import Testing
@testable import ParchiCore

/// Stands in for Apple's on-device model.
struct StubLocal: LocalInterpreter {
    var unavailableReason: String?
    var titles: [String] = ["Milk"]

    func interpret(_ input: String, now: Date, timeZone: TimeZone) async throws -> Interpretation {
        Interpretation(items: titles.map { AIItem(type: .shopping, title: $0, confidence: 0.6) })
    }
}

@MainActor
@Suite struct OnDeviceFallbackTests {
    let now = at("2026-12-03T10:00")

    func processor(cloud: StubTransport?, local: StubLocal?) throws -> CaptureProcessor {
        let store = ParchiStore(container: try ParchiStore.makeContainer(inMemory: true))
        let processor = CaptureProcessor(store: store, ai: cloud.map { ParchiAI(client: OpenAIClient(configuration: OpenAIConfiguration(apiKey: "k"), transport: $0)) })
        processor.fallback = local
        return processor
    }

    @Test func sortsOnTheMacWithoutAKey() async throws {
        let processor = try processor(cloud: nil, local: StubLocal())
        guard case .processed(let result) = try await processor.submit("buy milk", now: now, timeZone: london) else { Issue.record("not processed"); return }
        #expect(result.sortedOnDevice)
        #expect(result.added.map(\.title) == ["Milk"])
    }

    @Test func sortsOnTheMacWhenOffline() async throws {
        let processor = try processor(cloud: StubTransport(.failure(.notConnectedToInternet)), local: StubLocal())
        guard case .processed(let result) = try await processor.submit("buy milk", now: now, timeZone: london) else { Issue.record("not processed"); return }
        #expect(result.sortedOnDevice)
    }

    @Test func prefersTheCloudWhenItWorks() async throws {
        let cloud = StubTransport.reply(#"{"items": [], "completed_item_ids": [], "question": null, "question_could_be_note": false}"#)
        let processor = try processor(cloud: cloud, local: StubLocal())
        guard case .processed(let result) = try await processor.submit("buy milk", now: now, timeZone: london) else { Issue.record("not processed"); return }
        #expect(!result.sortedOnDevice)
        #expect(result.added.isEmpty)
    }

    @Test func canBeForcedForTheDemo() async throws {
        let cloud = StubTransport.reply("{}")
        let processor = try processor(cloud: cloud, local: StubLocal())
        processor.preferOnDevice = true
        guard case .processed(let result) = try await processor.submit("buy milk", now: now, timeZone: london) else { Issue.record("not processed"); return }
        #expect(result.sortedOnDevice)
        #expect(cloud.requests.isEmpty)
    }

    @Test func queuesWhenTheModelIsUnavailable() async throws {
        let processor = try processor(cloud: nil, local: StubLocal(unavailableReason: "Apple Intelligence is off."))
        guard case .queued = try await processor.submit("buy milk", now: now, timeZone: london) else { Issue.record("not queued"); return }
        #expect(try processor.store.pendingCaptures().count == 1)
    }

    @Test func leavesQuestionsAndCompletionsForTheCloud() async throws {
        let processor = try processor(cloud: nil, local: StubLocal())
        for text in ["what's the plumber's number?", "done milk", "Where did I park"] {
            guard case .queued = try await processor.submit(text, now: now, timeZone: london) else { Issue.record("\(text) not queued"); return }
        }
        #expect(try processor.store.items().isEmpty)
    }

    @Test func mapsTheModelsAnswer() {
        let item = OnDeviceAI.makeAIItem(type: "contact", title: "07700 900123", due: " ", remindAt: "2026-12-04T18:00",
                                         needsClarification: true, question: "Whose number is this?", people: [], phones: ["07700 900123"])
        #expect(item.type == .contact)
        #expect(item.due == nil && item.remindAt == "2026-12-04T18:00")
        #expect(item.zeroContext && item.clarificationQuestion == "Whose number is this?")
        #expect(OnDeviceAI.makeAIItem(type: "bogus", title: "x", due: "", remindAt: "", needsClarification: false, question: "", people: [], phones: []).type == .unknown)
    }
}
