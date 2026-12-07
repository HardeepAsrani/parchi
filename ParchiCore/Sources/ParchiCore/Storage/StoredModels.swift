import Foundation
import SwiftData

// SwiftData is Apple's database layer. A class marked `@Model` becomes a table:
// each stored property is a column, and SwiftData saves it to a file on disk.
//
// The rest of ParchiCore works with the plain `Capture` and `Item` structs,
// which are easy to test and pass around. These two classes are only the
// on-disk form, and convert to and from those structs. Enums are stored as
// their raw strings, because SwiftData can filter on strings reliably.

@Model
public final class StoredCapture {
    @Attribute(.unique) public var id: UUID
    public var createdAt: Date
    public var sourceRaw: String
    public var rawText: String?
    public var attachmentPath: String?
    public var timeZone: String
    public var statusRaw: String
    public var failureReason: String?

    public init(_ capture: Capture) {
        id = capture.id
        createdAt = capture.createdAt
        sourceRaw = capture.source.rawValue
        rawText = capture.rawText
        attachmentPath = capture.attachmentPath
        timeZone = capture.timeZone
        statusRaw = capture.status.rawValue
        failureReason = capture.failureReason
    }

    public func update(from capture: Capture) {
        rawText = capture.rawText
        attachmentPath = capture.attachmentPath
        statusRaw = capture.status.rawValue
        failureReason = capture.failureReason
    }

    public var capture: Capture {
        Capture(
            id: id, createdAt: createdAt, source: CaptureSource(rawValue: sourceRaw) ?? .text,
            rawText: rawText, attachmentPath: attachmentPath, timeZone: timeZone,
            status: CaptureStatus(rawValue: statusRaw) ?? .processing, failureReason: failureReason
        )
    }
}

@Model
public final class StoredItem {
    @Attribute(.unique) public var id: UUID
    public var captureId: UUID
    public var createdAt: Date
    public var updatedAt: Date
    public var typeRaw: String
    public var title: String
    public var details: String?
    public var dueDate: Date?
    public var dueHasTime: Bool
    public var remindAt: Date?
    public var timeZone: String
    /// `Entities` is a Codable struct; SwiftData stores it inside the row.
    public var entities: Entities
    public var label: String?
    public var needsClarification: Bool
    public var zeroContext: Bool
    public var clarificationQuestion: String?
    public var timesAsked: Int
    public var lastAskedAt: Date?
    public var stateRaw: String
    public var completedAt: Date?
    public var ekReminderId: String?
    public var ekEventId: String?
    public var endDate: Date?
    public var confidence: Double
    /// Added later; SwiftData adds the new column to existing databases by
    /// itself, because it's optional.
    public var enrichment: Enrichment?
    public var staleNudgedAt: Date?

    public init(_ item: Item) {
        id = item.id
        captureId = item.captureId
        createdAt = item.createdAt
        updatedAt = item.updatedAt
        typeRaw = item.type.rawValue
        title = item.title
        details = item.details
        dueDate = item.dueDate
        dueHasTime = item.dueHasTime
        remindAt = item.remindAt
        timeZone = item.timeZone
        entities = item.entities
        label = item.label
        needsClarification = item.needsClarification
        zeroContext = item.zeroContext
        clarificationQuestion = item.clarificationQuestion
        timesAsked = item.timesAsked
        lastAskedAt = item.lastAskedAt
        stateRaw = item.state.rawValue
        completedAt = item.completedAt
        ekReminderId = item.ekReminderId
        confidence = item.confidence
        enrichment = item.enrichment
        staleNudgedAt = item.staleNudgedAt
        ekEventId = item.ekEventId
        endDate = item.endDate
    }

    public func update(from item: Item) {
        updatedAt = item.updatedAt
        typeRaw = item.type.rawValue
        title = item.title
        details = item.details
        dueDate = item.dueDate
        dueHasTime = item.dueHasTime
        remindAt = item.remindAt
        timeZone = item.timeZone
        entities = item.entities
        label = item.label
        needsClarification = item.needsClarification
        zeroContext = item.zeroContext
        clarificationQuestion = item.clarificationQuestion
        timesAsked = item.timesAsked
        lastAskedAt = item.lastAskedAt
        stateRaw = item.state.rawValue
        completedAt = item.completedAt
        ekReminderId = item.ekReminderId
        confidence = item.confidence
        enrichment = item.enrichment
        staleNudgedAt = item.staleNudgedAt
        ekEventId = item.ekEventId
        endDate = item.endDate
    }

    public var item: Item {
        Item(
            id: id, captureId: captureId, createdAt: createdAt, updatedAt: updatedAt,
            type: ItemType(rawValue: typeRaw) ?? .unknown, title: title, details: details,
            dueDate: dueDate, dueHasTime: dueHasTime, remindAt: remindAt, timeZone: timeZone,
            entities: entities, label: label, needsClarification: needsClarification, zeroContext: zeroContext,
            clarificationQuestion: clarificationQuestion, timesAsked: timesAsked, lastAskedAt: lastAskedAt,
            state: ItemState(rawValue: stateRaw) ?? .open, completedAt: completedAt,
            ekReminderId: ekReminderId, confidence: confidence, enrichment: enrichment, staleNudgedAt: staleNudgedAt,
            endDate: endDate, ekEventId: ekEventId
        )
    }
}
