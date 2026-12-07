import Foundation

/// The three things Parchi asks the AI to do. Each pairs a system prompt with
/// a JSON schema and returns typed results.
public struct ParchiAI: Sendable {
    public var client: OpenAIClient

    public init(client: OpenAIClient) {
        self.client = client
    }

    /// Works out what an input to the box meant: new items, completions and/or
    /// a question. `openItems` lets the model match "done milk" to an item.
    /// With an `image` (a photo or screenshot), the model reads it too.
    public func interpret(
        _ input: String, image: ImageInput? = nil, openItems: [Item], now: Date = .now, timeZone: TimeZone = .current
    ) async throws -> Interpretation {
        try await client.structured(
            instructions: Prompts.interpretSystem,
            userText: Prompts.interpretUser(
                input: input, imageText: image?.recognizedText, hasImage: image != nil,
                openItems: openItems, now: now, timeZone: timeZone
            ),
            schemaName: "interpretation",
            schema: AISchemas.interpretation,
            images: image.map { [$0.dataURL] } ?? [],
            as: Interpretation.self
        )
    }

    /// Answers a question from saved items. Pass all items (done and archived
    /// too); the most relevant are chosen here.
    public func answer(
        _ question: String, items: [Item], now: Date = .now, timeZone: TimeZone = .current
    ) async throws -> Answer {
        let relevant = Retrieval.relevantItems(for: question, in: items)
        return try await client.structured(
            instructions: Prompts.answerSystem,
            userText: Prompts.answerUser(question: question, items: relevant, now: now, timeZone: timeZone),
            schemaName: "answer",
            schema: AISchemas.answer,
            as: Answer.self
        )
    }

    /// Drafts the message for a communication task, from related saved items.
    public func draft(_ item: Item, related: [Item], now: Date = .now, timeZone: TimeZone = .current) async throws -> DraftOutput {
        try await client.structured(
            instructions: Prompts.draftSystem,
            userText: Prompts.draftUser(item: item, related: related, now: now, timeZone: timeZone),
            schemaName: "draft",
            schema: AISchemas.draft,
            as: DraftOutput.self
        )
    }

    /// Identifies what to buy or book and finds links and a price, using
    /// OpenAI's web search tool (it runs on OpenAI's side).
    public func lookup(_ item: Item, region: String?) async throws -> LookupOutput {
        try await client.structured(
            instructions: Prompts.lookupSystem,
            userText: Prompts.lookupUser(item: item, region: region),
            schemaName: "lookup",
            schema: AISchemas.lookup,
            tools: [["type": "web_search"]],
            as: LookupOutput.self
        )
    }

    /// Updates an item with the user's reply to its clarifying question.
    public func relabel(
        _ item: Item, reply: String, now: Date = .now, timeZone: TimeZone = .current
    ) async throws -> Item {
        let relabel = try await client.structured(
            instructions: Prompts.relabelSystem,
            userText: Prompts.relabelUser(
                item: item, question: item.clarificationQuestion ?? "What is this?", reply: reply, timeZone: timeZone
            ),
            schemaName: "relabel",
            schema: AISchemas.relabel,
            as: Relabel.self
        )
        return ItemBuilder.apply(relabel, to: item, now: now)
    }
}
