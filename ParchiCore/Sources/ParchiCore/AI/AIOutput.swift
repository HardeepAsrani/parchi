import Foundation

// The shapes the AI returns. Each type has a matching JSON schema below; the
// property names are the camelCase form of the schema's snake_case keys
// (the decoder converts them).

/// What one input to the box meant. An input can mix new things, things the
/// user has done, and a question, so all three are returned together.
public struct Interpretation: Decodable, Equatable, Sendable {
    public var items: [AIItem]
    /// Ids of open items the user said they finished ("done milk").
    public var completedItemIds: [String]
    /// A question to answer from saved items, or nil.
    public var question: String?
    /// True when the input might have been a note rather than a question, so
    /// the app can offer "Save this as a note instead?".
    public var questionCouldBeNote: Bool

    public init(items: [AIItem], completedItemIds: [String] = [], question: String? = nil, questionCouldBeNote: Bool = false) {
        self.items = items
        self.completedItemIds = completedItemIds
        self.question = question
        self.questionCouldBeNote = questionCouldBeNote
    }
}

public struct AIItem: Decodable, Equatable, Sendable {
    public var type: ItemType
    public var title: String
    public var details: String?
    /// Local wall time: "YYYY-MM-DD" or "YYYY-MM-DDTHH:MM".
    public var due: String?
    /// Local wall time: "YYYY-MM-DDTHH:MM".
    public var remindAt: String?
    /// For events: when it ends, "YYYY-MM-DDTHH:MM". Optional so older
    /// replies decode.
    public var end: String?
    public var entities: Entities
    public var needsClarification: Bool
    public var zeroContext: Bool
    public var clarificationQuestion: String?
    public var confidence: Double
    /// Contacting someone (invite, reply, ask, remind someone, follow up,
    /// thank): Parchi drafts the message. Optional so older replies decode.
    public var communication: Bool?
    /// The user asked for links, a price or where to buy or book it.
    public var wantsLookup: Bool?

    public init(
        type: ItemType, title: String, details: String? = nil, due: String? = nil, remindAt: String? = nil,
        entities: Entities = .empty, needsClarification: Bool = false, zeroContext: Bool = false,
        clarificationQuestion: String? = nil, confidence: Double = 1, communication: Bool? = nil, wantsLookup: Bool? = nil,
        end: String? = nil
    ) {
        self.end = end
        self.type = type
        self.title = title
        self.details = details
        self.due = due
        self.remindAt = remindAt
        self.entities = entities
        self.needsClarification = needsClarification
        self.zeroContext = zeroContext
        self.clarificationQuestion = clarificationQuestion
        self.confidence = confidence
        self.communication = communication
        self.wantsLookup = wantsLookup
    }
}

public struct Answer: Decodable, Equatable, Sendable {
    public var answer: String
    /// Ids of the saved items the answer came from, to show as sources.
    public var usedItemIds: [String]
}

/// A drafted message for a communication task.
public struct DraftOutput: Decodable, Equatable, Sendable {
    public var draftText: String?
    /// A clearer title using the saved context, e.g. "Invite Brian to Maya's 30th".
    public var betterTitle: String?
    public var contact: String?
    public var usedItemIds: [String]
}

/// What a web lookup found.
public struct LookupOutput: Decodable, Equatable, Sendable {
    public struct FoundLink: Decodable, Equatable, Sendable {
        public var title: String
        public var url: String
    }

    public var identified: String?
    /// What to search a shop for, e.g. "Project Hail Mary Andy Weir".
    public var searchQuery: String
    public var links: [FoundLink]
    public var price: String?
    public var priceSource: String?
}

/// An item updated with the user's reply to a clarifying question.
public struct Relabel: Decodable, Equatable, Sendable {
    public var type: ItemType
    public var title: String
    public var label: String
    public var details: String?
    public var entities: Entities
}

enum AISchemas {
    static let entities = JSONSchema.object([
        "people": JSONSchema.array(of: JSONSchema.string()),
        "phones": JSONSchema.array(of: JSONSchema.string(), "Phone numbers exactly as written"),
        "emails": JSONSchema.array(of: JSONSchema.string()),
        "urls": JSONSchema.array(of: JSONSchema.string()),
        "places": JSONSchema.array(of: JSONSchema.string()),
        "amounts": JSONSchema.array(of: JSONSchema.string(), "Money amounts with currency, e.g. £45"),
    ])

    static let itemType = JSONSchema.oneOf(ItemType.allCases.map(\.rawValue))

    static let interpretation = JSONSchema.object([
        "items": JSONSchema.array(of: JSONSchema.object([
            "type": itemType,
            "title": JSONSchema.string("Short, clear title"),
            "details": JSONSchema.nullable(JSONSchema.string("Anything useful that doesn't fit the title")),
            "due": JSONSchema.nullable(JSONSchema.string("Local date YYYY-MM-DD, or date and time YYYY-MM-DDTHH:MM")),
            "remind_at": JSONSchema.nullable(JSONSchema.string("Local date and time YYYY-MM-DDTHH:MM")),
            "end": JSONSchema.nullable(JSONSchema.string("Events only: when it ends, YYYY-MM-DDTHH:MM")),
            "entities": entities,
            "needs_clarification": JSONSchema.boolean(),
            "zero_context": JSONSchema.boolean(),
            "clarification_question": JSONSchema.nullable(JSONSchema.string()),
            "confidence": JSONSchema.number("0 to 1"),
            "communication": JSONSchema.boolean("Contacting someone: invite, reply, ask, remind someone, follow up, thank"),
            "wants_lookup": JSONSchema.boolean("The user asked for a link, price, or where to buy or book it"),
        ]), "New things to remember"),
        "completed_item_ids": JSONSchema.array(of: JSONSchema.string(), "Ids of open items the user says are done"),
        "question": JSONSchema.nullable(JSONSchema.string("A question to answer from saved items")),
        "question_could_be_note": JSONSchema.boolean(),
    ])

    static let answer = JSONSchema.object([
        "answer": JSONSchema.string(),
        "used_item_ids": JSONSchema.array(of: JSONSchema.string()),
    ])

    static let draft = JSONSchema.object([
        "draft_text": JSONSchema.nullable(JSONSchema.string("The message, as the user would send it")),
        "better_title": JSONSchema.nullable(JSONSchema.string()),
        "contact": JSONSchema.nullable(JSONSchema.string("Phone number or email of the person, from the saved items")),
        "used_item_ids": JSONSchema.array(of: JSONSchema.string()),
    ])

    static let lookup = JSONSchema.object([
        "identified": JSONSchema.nullable(JSONSchema.string()),
        "search_query": JSONSchema.string(),
        "links": JSONSchema.array(of: JSONSchema.object([
            "title": JSONSchema.string(),
            "url": JSONSchema.string(),
        ])),
        "price": JSONSchema.nullable(JSONSchema.string("Approximate price with currency, e.g. £8.99")),
        "price_source": JSONSchema.nullable(JSONSchema.string("Domain of the page the price came from")),
    ])

    static let relabel = JSONSchema.object([
        "type": itemType,
        "title": JSONSchema.string(),
        "label": JSONSchema.string("The user's context, tidied up, e.g. \"Raj, plumber\""),
        "details": JSONSchema.nullable(JSONSchema.string()),
        "entities": entities,
    ])
}
