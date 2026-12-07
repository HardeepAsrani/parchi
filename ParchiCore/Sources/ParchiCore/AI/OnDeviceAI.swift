import Foundation
import FoundationModels

/// Something that can sort a capture without OpenAI. The real one is
/// `OnDeviceAI`; tests use a stub.
public protocol LocalInterpreter: Sendable {
    /// Nil when it can be used; otherwise why not, in plain words.
    var unavailableReason: String? { get }
    func interpret(_ input: String, now: Date, timeZone: TimeZone) async throws -> Interpretation
}

/// The fallback when there's no API key, the Mac is offline, or OpenAI fails:
/// Apple's on-device model (the Foundation Models framework, part of Apple
/// Intelligence). It's smaller than OpenAI's models, so it only does the
/// basics: split, categorise and find dates. It needs a Mac with Apple
/// Intelligence turned on; Parchi checks before using it.
public struct OnDeviceAI: LocalInterpreter {
    public init() {}

    public var unavailableReason: String? {
        switch SystemLanguageModel.default.availability {
        case .available:
            return nil
        case .unavailable(.deviceNotEligible):
            return "This Mac can't run Apple Intelligence."
        case .unavailable(.appleIntelligenceNotEnabled):
            return "Apple Intelligence is off. Turn it on in System Settings → Apple Intelligence & Siri."
        case .unavailable(.modelNotReady):
            return "Apple Intelligence is still getting its model ready. Try again later."
        case .unavailable:
            return "Apple's on-device model isn't available."
        }
    }

    public func interpret(_ input: String, now: Date, timeZone: TimeZone) async throws -> Interpretation {
        let session = LanguageModelSession(instructions: Self.instructions)
        let prompt = """
        \(LocalDateTime.describeNow(now, in: timeZone))

        Sort this into items:
        \(input)
        """
        // `generating:` makes the model fill in a `LocalCapture` value
        // directly, instead of free text we'd have to parse.
        let response = try await session.respond(to: prompt, generating: LocalCapture.self)
        return Interpretation(items: response.content.items.map(Self.aiItem))
    }

    static let instructions = """
    You sort notes for a to-do app. Split the input into separate things to remember. For each one give \
    a type, a short clear title, and dates as local time: due as YYYY-MM-DD or YYYY-MM-DDTHH:MM, and \
    remindAt as YYYY-MM-DDTHH:MM, resolved against the current time given. Leave a date empty when there \
    is none. Set needsClarification for a bare phone number, link or unexplained word, with a short \
    question about it. Never invent facts.
    """

    static func aiItem(_ item: LocalItem) -> AIItem {
        makeAIItem(
            type: item.type, title: item.title, due: item.due, remindAt: item.remindAt,
            needsClarification: item.needsClarification, question: item.clarificationQuestion,
            people: item.people, phones: item.phones
        )
    }

    /// Turns the on-device model's answer into the same shape OpenAI's
    /// answers have, so the rest of Parchi doesn't care which one ran.
    static func makeAIItem(
        type: String, title: String, due: String, remindAt: String, needsClarification: Bool, question: String,
        people: [String], phones: [String]
    ) -> AIItem {
        func value(_ text: String) -> String? {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        return AIItem(
            type: ItemType(rawValue: type) ?? .unknown,
            title: title,
            due: value(due),
            remindAt: value(remindAt),
            entities: Entities(people: people, phones: phones),
            needsClarification: needsClarification,
            // Only a bare number counts as having no context at all.
            zeroContext: needsClarification && !phones.isEmpty && title.filter(\.isLetter).isEmpty,
            clarificationQuestion: value(question),
            // The small model is less reliable; say so.
            confidence: 0.6
        )
    }
}

/// What the on-device model fills in. `@Generable` describes the shape to the
/// model; `@Guide` gives it hints and limits.
@Generable
struct LocalCapture {
    @Guide(description: "Each separate thing to remember")
    var items: [LocalItem]
}

@Generable
struct LocalItem {
    @Guide(description: "What kind of thing it is", .anyOf(["task", "reminder", "event", "shopping", "note", "contact", "idea", "read_later", "unknown"]))
    var type: String
    @Guide(description: "A short, clear title")
    var title: String
    @Guide(description: "Due date as YYYY-MM-DD or YYYY-MM-DDTHH:MM, or empty")
    var due: String
    @Guide(description: "When to remind, as YYYY-MM-DDTHH:MM, or empty")
    var remindAt: String
    @Guide(description: "True for a bare phone number, link or unexplained word")
    var needsClarification: Bool
    @Guide(description: "A short question asking what it is, or empty")
    var clarificationQuestion: String
    @Guide(description: "Names of people mentioned")
    var people: [String]
    @Guide(description: "Phone numbers, exactly as written")
    var phones: [String]
}
