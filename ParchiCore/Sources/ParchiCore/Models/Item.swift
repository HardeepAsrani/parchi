import Foundation

/// What kind of thing an item is. The raw values are the exact strings the AI
/// returns, so they double as the JSON schema's allowed values.
public enum ItemType: String, Codable, CaseIterable, Sendable {
    case task
    case reminder
    /// Something happening at a set time that you attend: a film, a dinner,
    /// a meeting, a flight. Goes to Apple Calendar.
    case event
    case shopping
    case note
    case contact
    case idea
    case readLater = "read_later"
    case unknown
}

public enum ItemState: String, Codable, Sendable {
    case open
    case done
    case archived
}

/// Details pulled out of an item's text. Values are kept as the user wrote
/// them (a phone number stays "07700 900123", not a normalised form).
public struct Entities: Codable, Equatable, Sendable {
    public var people: [String]
    public var phones: [String]
    public var emails: [String]
    public var urls: [String]
    public var places: [String]
    public var amounts: [String]

    public init(
        people: [String] = [], phones: [String] = [], emails: [String] = [],
        urls: [String] = [], places: [String] = [], amounts: [String] = []
    ) {
        self.people = people
        self.phones = phones
        self.emails = emails
        self.urls = urls
        self.places = places
        self.amounts = amounts
    }

    public static let empty = Entities()

    /// Every value in one list, for searching.
    public var allValues: [String] {
        people + phones + emails + urls + places + amounts
    }
}

/// One thing extracted from a capture: a task, a shopping item, a note, etc.
public struct Item: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var captureId: UUID
    public var createdAt: Date
    public var updatedAt: Date

    public var type: ItemType
    public var title: String
    public var details: String?

    /// When the item is due. If `dueHasTime` is false, only the day matters
    /// (an "all-day" date) and the time part of `dueDate` is midnight.
    public var dueDate: Date?
    public var dueHasTime: Bool
    /// When an event ends. Nil means "an hour after it starts".
    public var endDate: Date?
    /// When to nudge the user. Always a specific moment.
    public var remindAt: Date?
    /// The time zone identifier (e.g. "Europe/London") the dates were resolved in.
    public var timeZone: String

    public var entities: Entities
    /// Context the user gave later, e.g. "Raj, plumber".
    public var label: String?

    public var needsClarification: Bool
    /// True when there was nothing at all to go on (a bare number or link).
    /// These are the items worth a notification; others wait for the next visit.
    public var zeroContext: Bool
    public var clarificationQuestion: String?
    public var timesAsked: Int
    public var lastAskedAt: Date?

    public var state: ItemState
    public var completedAt: Date?
    /// The matching Apple Reminders item, once it has been written there.
    public var ekReminderId: String?
    /// The matching Apple Calendar event, for events.
    public var ekEventId: String?
    /// 0...1, how sure the AI was.
    public var confidence: Double
    /// A drafted message, or links and a price, added after saving.
    public var enrichment: Enrichment?
    /// When Parchi asked "still want this?" about the item, if it has.
    public var staleNudgedAt: Date?

    public init(
        id: UUID = UUID(),
        captureId: UUID,
        createdAt: Date,
        updatedAt: Date? = nil,
        type: ItemType,
        title: String,
        details: String? = nil,
        dueDate: Date? = nil,
        dueHasTime: Bool = false,
        remindAt: Date? = nil,
        timeZone: String,
        entities: Entities = .empty,
        label: String? = nil,
        needsClarification: Bool = false,
        zeroContext: Bool = false,
        clarificationQuestion: String? = nil,
        timesAsked: Int = 0,
        lastAskedAt: Date? = nil,
        state: ItemState = .open,
        completedAt: Date? = nil,
        ekReminderId: String? = nil,
        confidence: Double = 1,
        enrichment: Enrichment? = nil,
        staleNudgedAt: Date? = nil,
        endDate: Date? = nil,
        ekEventId: String? = nil
    ) {
        self.endDate = endDate
        self.ekEventId = ekEventId
        self.id = id
        self.captureId = captureId
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
        self.type = type
        self.title = title
        self.details = details
        self.dueDate = dueDate
        self.dueHasTime = dueHasTime
        self.remindAt = remindAt
        self.timeZone = timeZone
        self.entities = entities
        self.label = label
        self.needsClarification = needsClarification
        self.zeroContext = zeroContext
        self.clarificationQuestion = clarificationQuestion
        self.timesAsked = timesAsked
        self.lastAskedAt = lastAskedAt
        self.state = state
        self.completedAt = completedAt
        self.ekReminderId = ekReminderId
        self.confidence = confidence
        self.enrichment = enrichment
        self.staleNudgedAt = staleNudgedAt
    }

    /// Whether the item should go to Apple Reminders.
    public var isScheduled: Bool { dueDate != nil || remindAt != nil }
}
