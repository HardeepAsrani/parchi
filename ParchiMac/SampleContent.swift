import Foundation
import ParchiCore

/// Made-up content for "Show sample content" in Settings → Demo, so every part
/// of the box can be seen before it's built.
enum SampleContent {
    private static let captureId = UUID()
    private static let now = Date.now

    private static func item(_ title: String, _ type: ItemType, due: Date? = nil, hasTime: Bool = false) -> Item {
        Item(captureId: captureId, createdAt: now, type: type, title: title,
             dueDate: due, dueHasTime: hasTime, timeZone: TimeZone.current.identifier)
    }

    private static func day(_ offset: Int, hour: Int? = nil) -> Date {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: calendar.date(byAdding: .day, value: offset, to: now) ?? now)
        guard let hour else { return start }
        return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: start) ?? start
    }

    static let result = CaptureResult(
        captureId: captureId,
        added: [
            item("Call Mom about Sunday", .task, due: day(1, hour: 18), hasTime: true),
            item("Renew car insurance", .task, due: day(12)),
            item("Milk", .shopping),
            item("Dentist", .reminder, due: day(5, hour: 15), hasTime: true),
        ],
        completed: [],
        answer: "Raj the plumber's number is 07700 900123.",
        answerSources: [item("Raj (plumber): 07700 900123", .contact)],
        questionCouldBeNote: true
    )

    static let question = Item(
        captureId: captureId, createdAt: now, type: .contact, title: "07700 900123",
        timeZone: TimeZone.current.identifier, needsClarification: true, zeroContext: true,
        clarificationQuestion: "Whose number is 07700 900123?"
    )

    static let digest = Digest(
        today: [item("Call Mom about Sunday", .task, due: day(0, hour: 18), hasTime: true),
                item("Pick up dry cleaning", .task, due: day(0)),
                item("Dentist", .reminder, due: day(0, hour: 15), hasTime: true)],
        overdue: [item("Pay parking ticket", .task, due: day(-1))],
        questionCount: 1
    )

    static let openEntries = Overview.entries([
        item("Pay parking ticket", .task, due: day(-1)),
        item("Dentist", .reminder, due: day(0, hour: 15), hasTime: true),
        item("Call Mom about Sunday", .task, due: day(1, hour: 18), hasTime: true),
        item("Renew car insurance", .task, due: day(12)),
        item("Milk", .shopping),
        item("Raj (plumber): 07700 900123", .contact),
        item("Project Hail Mary", .readLater),
    ], now: now, timeZone: .current)
}
