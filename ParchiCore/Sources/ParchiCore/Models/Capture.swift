import Foundation

public enum CaptureSource: String, Codable, Sendable {
    case text
    case paste
    case image
    case voice
    case share
}

public enum CaptureStatus: String, Codable, Sendable {
    /// Saved, waiting for (or in the middle of) AI processing. A capture stays
    /// here while offline, and the app retries it later.
    case processing
    case processed
    /// Processing failed for a reason a retry won't fix (e.g. a refusal).
    case failed
    /// The user pressed Undo. The raw text is kept, but it isn't reprocessed.
    case undone
}

/// One submission from the user, kept exactly as entered. It is saved before
/// any AI processing, so nothing is lost if the network or the API fails, and
/// items can be reprocessed later with a better prompt or model.
public struct Capture: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var createdAt: Date
    public var source: CaptureSource
    public var rawText: String?
    public var attachmentPath: String?
    /// The time zone the user was in, so relative dates resolve the same way
    /// if the capture is processed later.
    public var timeZone: String
    public var status: CaptureStatus
    public var failureReason: String?

    public init(
        id: UUID = UUID(),
        createdAt: Date,
        source: CaptureSource,
        rawText: String? = nil,
        attachmentPath: String? = nil,
        timeZone: String,
        status: CaptureStatus = .processing,
        failureReason: String? = nil
    ) {
        self.id = id
        self.createdAt = createdAt
        self.source = source
        self.rawText = rawText
        self.attachmentPath = attachmentPath
        self.timeZone = timeZone
        self.status = status
        self.failureReason = failureReason
    }
}
