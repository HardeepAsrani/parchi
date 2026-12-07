import Foundation
import Testing
@testable import ParchiCore

@Suite struct RelatedItemsTests {
    @Test func findsThePartyAndThePerson() {
        var invite = makeItem(title: "Invite Brian to the birthday party")
        invite.entities = Entities(people: ["Brian"])
        let party = makeItem(title: "Maya's 30th birthday party, Sat 14th, 7pm, The Crown", type: .note)
        var brian = makeItem(title: "Brian: 07700 900456", type: .contact)
        brian.entities = Entities(people: ["Brian"], phones: ["07700 900456"])
        let other = makeItem(title: "Invite Sam to lunch")
        let milk = makeItem(title: "Milk", type: .shopping)

        let related = Retrieval.related(to: invite, in: [invite, party, brian, other, milk])
        #expect(Set(related.map(\.title)) == [party.title, brian.title])
        #expect(related.first?.id == brian.id)
    }

    @Test func includesDoneAndArchivedItems() {
        var invite = makeItem(title: "Reply to Sam about the invoice")
        invite.entities = Entities(people: ["Sam"])
        let archived = makeItem(title: "Sam asked for the invoice by Friday", type: .note, state: .archived)
        #expect(Retrieval.related(to: invite, in: [archived]).map(\.title) == [archived.title])
    }
}

@Suite struct AmazonLinkTests {
    @Test(arguments: [("GB", "amazon.co.uk"), ("IN", "amazon.in"), ("US", "amazon.com"), ("de", "amazon.de"), ("ZZ", "amazon.com")])
    func picksTheRegionalSite(_ region: String, _ domain: String) {
        #expect(AmazonLink.domain(forRegion: region) == domain)
    }

    @Test func buildsASearchLink() throws {
        let link = try #require(AmazonLink.search("Project Hail Mary Andy Weir", region: "GB"))
        #expect(link.url == "https://www.amazon.co.uk/s?k=Project%20Hail%20Mary%20Andy%20Weir")
        #expect(link.domain == "amazon.co.uk")
    }
}

@Suite struct EnrichmentFlagTests {
    let now = at("2026-12-03T10:00")

    @Test func marksCommunicationTasksForADraft() {
        let item = ItemBuilder.makeItem(from: AIItem(type: .task, title: "Invite Brian", communication: true), captureId: UUID(), now: now, timeZone: london)
        #expect(item?.enrichment == Enrichment(kind: .draft))
    }

    @Test func prefersALookupWhenAskedFor() {
        let item = ItemBuilder.makeItem(from: AIItem(type: .shopping, title: "Buy Project Hail Mary", communication: true, wantsLookup: true), captureId: UUID(), now: now, timeZone: london)
        #expect(item?.enrichment?.kind == .lookup)
    }

    @Test func leavesOrdinaryItemsAlone() {
        #expect(ItemBuilder.makeItem(from: AIItem(type: .shopping, title: "Milk"), captureId: UUID(), now: now, timeZone: london)?.enrichment == nil)
    }
}

@MainActor
@Suite struct EnrichTests {
    let now = at("2026-12-03T10:00")

    func processor(_ transport: StubTransport?) throws -> CaptureProcessor {
        let store = ParchiStore(container: try ParchiStore.makeContainer(inMemory: true))
        return CaptureProcessor(store: store, ai: transport.map { ParchiAI(client: OpenAIClient(configuration: OpenAIConfiguration(apiKey: "k"), transport: $0)) })
    }

    @Test func draftsAMessageFromRelatedItems() async throws {
        let party = makeItem(title: "Maya's 30th birthday party, Sat 14th, 7pm, The Crown", type: .note)
        var invite = makeItem(title: "Invite Brian to the birthday party")
        invite.enrichment = Enrichment(kind: .draft)
        let reply = """
        {"draft_text": " Hey Brian! Maya's 30th is on Saturday the 14th, 7pm at The Crown. Hope you can make it! ",
         "better_title": "Invite Brian to Maya's 30th", "contact": "07700 900456",
         "used_item_ids": ["\(party.id.uuidString)", "\(UUID().uuidString)"]}
        """
        let transport = StubTransport.reply(reply)
        let processor = try processor(transport)
        try processor.store.add([party, invite])

        let enriched = await processor.enrich(invite, region: "GB", now: now)
        let enrichment = try #require(enriched.enrichment)
        #expect(enrichment.status == .done)
        #expect(enrichment.draftText == "Hey Brian! Maya's 30th is on Saturday the 14th, 7pm at The Crown. Hope you can make it!")
        #expect(enrichment.contact == "07700 900456")
        // An id the model made up is dropped; only items we sent count.
        #expect(enrichment.relatedItemIds == [party.id])
        #expect(enriched.title == "Invite Brian to Maya's 30th")
        #expect(try processor.store.items().first { $0.id == invite.id } == enriched)
        let body = String(decoding: try #require(transport.requests.first?.httpBody), as: UTF8.self)
        #expect(body.contains("Maya's 30th birthday party"))
        #expect(!body.contains("web_search"))
    }

    @Test func looksUpLinksAndAPriceWithWebSearch() async throws {
        var book = makeItem(title: "Buy Project Hail Mary by Andy Weir", type: .shopping)
        book.enrichment = Enrichment(kind: .lookup)
        let reply = """
        {"identified": "Project Hail Mary by Andy Weir", "search_query": "Project Hail Mary Andy Weir",
         "links": [{"title": "Publisher page", "url": "https://www.example-books.com/hail-mary"},
                   {"title": "Amazon again", "url": "https://www.amazon.co.uk/s?k=Project+Hail+Mary"},
                   {"title": "Same page again", "url": "https://www.example-books.com/hail-mary"},
                   {"title": "Not a web link", "url": "javascript:alert(1)"}],
         "price": "£8.99", "price_source": "amazon.co.uk"}
        """
        let transport = StubTransport.reply(reply)
        let processor = try processor(transport)
        try processor.store.add([book])

        let enrichment = try #require(await processor.enrich(book, region: "GB", now: now).enrichment)
        #expect(enrichment.status == .done)
        #expect(enrichment.identified == "Project Hail Mary by Andy Weir")
        #expect(enrichment.links.map(\.domain) == ["amazon.co.uk", "example-books.com"])
        #expect(enrichment.price == "£8.99" && enrichment.checkedAt == now)
        let body = String(decoding: try #require(transport.requests.first?.httpBody), as: UTF8.self)
        #expect(body.contains(#""tools":[{"type":"web_search"}]"#))
    }

    @Test func staysPendingWhenOfflineAndFailsOnRefusal() async throws {
        var invite = makeItem(title: "Invite Brian")
        invite.enrichment = Enrichment(kind: .draft)

        let offline = try processor(StubTransport(.failure(.notConnectedToInternet)))
        try offline.store.add([invite])
        #expect(await offline.enrich(invite, region: nil, now: now).enrichment?.status == .pending)
        #expect(try offline.pendingEnrichments().map(\.id) == [invite.id])

        let refused = try processor(StubTransport(.response(status: 200, body: """
        {"status": "completed", "output": [{"type": "message", "content": [{"type": "refusal", "refusal": "No."}]}]}
        """)))
        try refused.store.add([invite])
        let failed = await refused.enrich(invite, region: nil, now: now)
        #expect(failed.enrichment?.status == .failed)
        #expect(failed.title == "Invite Brian")
        #expect(try refused.pendingEnrichments().isEmpty)
    }

    @Test func remindersNotesCarryTheDraftAndLinks() {
        var item = makeItem(title: "Invite Brian", due: "2026-12-10")
        item.enrichment = Enrichment(kind: .draft, status: .done, draftText: "Hey Brian!", contact: "07700 900456",
                                     links: [Enrichment.Link(title: "Venue", url: "https://thecrown.example", domain: "thecrown.example")],
                                     price: "£8.99", priceSource: "amazon.co.uk", checkedAt: at("2026-12-03T10:00"))
        let notes = ReminderDraft.make(for: item).notes ?? ""
        #expect(notes.contains("Draft message:\nHey Brian!"))
        #expect(notes.contains("Contact: 07700 900456"))
        #expect(notes.contains("About £8.99 at amazon.co.uk, checked"))
        #expect(notes.contains("Venue (thecrown.example): https://thecrown.example"))
    }

    @Test func storesTheEnrichment() throws {
        let store = ParchiStore(container: try ParchiStore.makeContainer(inMemory: true))
        var item = makeItem(title: "x")
        item.enrichment = Enrichment(kind: .lookup, status: .done, links: [Enrichment.Link(title: "a", url: "https://a.example", domain: "a.example")])
        try store.add([item])
        #expect(try store.items() == [item])
    }
}
