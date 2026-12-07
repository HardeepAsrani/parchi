import Foundation
import Testing
@testable import ParchiCore

@Suite struct RetrievalTests {
    @Test func sendsEverythingNewestFirstWhenThereAreFewItems() {
        let old = makeItem(title: "old", createdAt: at("2026-11-01T09:00"))
        let new = makeItem(title: "new", createdAt: at("2026-12-01T09:00"))
        #expect(Retrieval.relevantItems(for: "anything", in: [old, new]).map(\.title) == ["new", "old"])
    }

    @Test func putsMatchingItemsFirstWhenThereAreMany() {
        var plumber = makeItem(title: "07700 900123", type: .contact, createdAt: at("2026-10-01T09:00"))
        plumber.label = "Raj, plumber"
        let filler = (1...10).map { makeItem(title: "Item \($0)", createdAt: at("2026-12-01T09:00").addingTimeInterval(Double($0))) }
        let result = Retrieval.relevantItems(for: "What's the plumber's number?", in: filler + [plumber], limit: 5)
        #expect(result.count == 5)
        #expect(result.first?.id == plumber.id)
    }

    @Test func extractsKeywords() {
        #expect(Retrieval.keywords(in: "What's the plumber's number?") == ["plumber", "number"])
        #expect(Retrieval.keywords(in: "Which books did Raj mention") == ["book", "raj", "mention"])
        #expect(Retrieval.keywords(in: "the glass") == ["glass"])
    }
}

@Suite struct SchemaTests {
    /// Structured output rejects objects that don't list every property as
    /// required or that allow extra properties. Check all of ours.
    @Test(arguments: [AISchemas.interpretation, AISchemas.answer, AISchemas.relabel])
    func everyObjectIsClosedAndFullyRequired(_ schema: JSONValue) {
        var objects = 0
        func visit(_ value: JSONValue) {
            switch value {
            case .object(let fields):
                if fields["type"] == "object" {
                    objects += 1
                    guard case .object(let properties) = fields["properties"] else {
                        Issue.record("Object without properties"); return
                    }
                    #expect(fields["additionalProperties"] == false)
                    #expect(fields["required"] == .array(properties.keys.sorted().map { .string($0) }))
                }
                fields.values.forEach(visit)
            case .array(let values):
                values.forEach(visit)
            default:
                break
            }
        }
        visit(schema)
        #expect(objects > 0)
    }

    @Test func itemTypesMatchTheModel() {
        guard case .object(let fields) = AISchemas.itemType else { Issue.record("Not an object"); return }
        #expect(fields["enum"] == ["task", "reminder", "event", "shopping", "note", "contact", "idea", "read_later", "unknown"])
    }

    @Test func decodesAnInterpretation() throws {
        let json = """
        {"items": [{"type": "read_later", "title": "Project Hail Mary", "details": null, "due": null, "remind_at": null,
                    "entities": {"people": ["Andy Weir"], "phones": [], "emails": [], "urls": [], "places": [], "amounts": []},
                    "needs_clarification": false, "zero_context": false, "clarification_question": null, "confidence": 0.9}],
         "completed_item_ids": ["abc"], "question": null, "question_could_be_note": false}
        """
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let result = try decoder.decode(Interpretation.self, from: Data(json.utf8))
        #expect(result.items.first?.type == .readLater)
        #expect(result.items.first?.entities.people == ["Andy Weir"])
        #expect(result.completedItemIds == ["abc"])
    }
}
