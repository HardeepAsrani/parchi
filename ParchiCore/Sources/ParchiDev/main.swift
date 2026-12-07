// A developer tool for trying Parchi's AI steps against the real OpenAI API,
// without the app. Items live only in memory for one run.
//
//   export OPENAI_API_KEY=...               (never commit it)
//   swift run ParchiDev interpret "call mom about sunday, buy milk"
//   swift run ParchiDev demo                (runs the hackathon demo flow)
//
// Optional: PARCHI_MODEL=gpt-6.2-sol to try a stronger model (the default
// is the cheap gpt-6-luna, to save tokens while developing).

import Foundation
import ParchiCore

let arguments = Array(CommandLine.arguments.dropFirst())
guard let command = arguments.first, ["interpret", "demo", "photo", "legwork", "ondevice"].contains(command) else {
    print("""
    Usage:
      ParchiDev interpret "<text>"   Show how one input is understood
      ParchiDev demo                 Run the demo: capture, ask later, answer, complete, digest
      ParchiDev photo <file> [text]  Show how a photo or screenshot is understood
      ParchiDev legwork [photo]      Draft an invite from saved items; look up a book (from a cover photo)
      ParchiDev ondevice "<text>"    Sort text with Apple's on-device model (no API key needed)
    Needs OPENAI_API_KEY in the environment. PARCHI_MODEL overrides the model.
    """)
    exit(arguments.isEmpty || arguments.first == "--help" ? 0 : 1)
}

if command == "ondevice" {
    let local = OnDeviceAI()
    if let reason = local.unavailableReason {
        print("On-device model unavailable: \(reason)")
        exit(1)
    }
    let started = Date()
    let result = try await local.interpret(arguments.dropFirst().joined(separator: " "), now: .now, timeZone: .current)
    print("Sorted on this Mac in \(String(format: "%.1f", Date().timeIntervalSince(started)))s:")
    for item in ItemBuilder.makeItems(from: result, captureId: UUID(), now: .now, timeZone: .current) {
        var line = "  [\(item.type.rawValue)] \(item.title)"
        if let due = item.dueDate { line += " · due \(LocalDateTime.format(due, hasTime: item.dueHasTime, in: .current))" }
        if let remind = item.remindAt { line += " · remind \(LocalDateTime.format(remind, hasTime: true, in: .current))" }
        if item.needsClarification { line += " · ? \(item.clarificationQuestion ?? "")" }
        print(line)
    }
    exit(0)
}

let environment = ProcessInfo.processInfo.environment
guard let apiKey = environment["OPENAI_API_KEY"], !apiKey.isEmpty else {
    print("Set OPENAI_API_KEY first.")
    exit(1)
}
let configuration = OpenAIConfiguration(
    apiKey: apiKey, model: environment["PARCHI_MODEL"] ?? OpenAIConfiguration.defaultModel
)
let ai = ParchiAI(client: OpenAIClient(configuration: configuration))
let timeZone = TimeZone.current
print("Model: \(configuration.model) · \(LocalDateTime.describeNow(.now, in: timeZone))\n")

var items: [Item] = []

@MainActor func show(_ item: Item) {
    var line = "  [\(item.type.rawValue)] \(item.title)"
    if let due = item.dueDate { line += " · due \(LocalDateTime.format(due, hasTime: item.dueHasTime, in: timeZone))" }
    if let end = item.endDate { line += " · ends \(LocalDateTime.format(end, hasTime: true, in: timeZone))" }
    if let remind = item.remindAt { line += " · remind \(LocalDateTime.format(remind, hasTime: true, in: timeZone))" }
    if let label = item.label { line += " · label “\(label)”" }
    if item.needsClarification { line += "\n      ? \(item.clarificationQuestion ?? "") (zero context: \(item.zeroContext))" }
    if let details = item.details { line += "\n      details: \(details)" }
    let entities = item.entities.allValues
    if !entities.isEmpty { line += "\n      entities: \(entities.joined(separator: ", "))" }
    print(line + String(format: "\n      confidence %.2f", item.confidence))
}

/// Sends one input through the same steps the app will: interpret, save new
/// items, tick off completed ones, answer a question.
@MainActor func submit(_ input: String) async throws {
    print("> \(input)")
    let started = Date()
    let open = items.filter { $0.state == .open }
    let result = try await ai.interpret(input, openItems: open, timeZone: timeZone)
    let captureId = UUID()
    let newItems = ItemBuilder.makeItems(from: result, captureId: captureId, now: .now, timeZone: timeZone)
    items += newItems
    if !newItems.isEmpty {
        print("Added \(newItems.count) \(newItems.count == 1 ? "item" : "items") ✓ (\(String(format: "%.1f", Date().timeIntervalSince(started)))s)")
        newItems.forEach(show)
    }
    for done in ItemBuilder.completedItems(ids: result.completedItemIds, openItems: open) {
        if let index = items.firstIndex(where: { $0.id == done.id }) {
            items[index].state = .done
            print("Done ✓ \(done.title)")
        }
    }
    if let question = result.question {
        let answer = try await ai.answer(question, items: items, timeZone: timeZone)
        print("Answer: \(answer.answer)")
        let sources = items.filter { answer.usedItemIds.contains($0.id.uuidString) }.map(\.title)
        if !sources.isEmpty { print("  Based on: \(sources.joined(separator: "; "))") }
        if result.questionCouldBeNote { print("  (Save this as a note instead?)") }
    }
    print("")
}

do {
    switch command {
    case "interpret":
        try await submit(arguments.dropFirst().joined(separator: " "))

    case "legwork":
        let processor = CaptureProcessor(store: ParchiStore(container: try ParchiStore.makeContainer(inMemory: true)), ai: ai)
        let saturday = Calendar.current.nextDate(after: .now, matching: DateComponents(hour: 19, weekday: 7), matchingPolicy: .nextTime)!
        var party = Item(captureId: UUID(), createdAt: .now.addingTimeInterval(-9 * 86_400), type: .reminder,
                         title: "Maya's 30th birthday party", details: "At The Crown, 7pm", dueDate: saturday, dueHasTime: true,
                         timeZone: timeZone.identifier)
        party.entities = Entities(people: ["Maya"], places: ["The Crown"])
        var brian = Item(captureId: UUID(), createdAt: .now.addingTimeInterval(-9 * 86_400), type: .contact,
                         title: "Brian: 07700 900456", timeZone: timeZone.identifier, label: "Brian, friend")
        brian.entities = Entities(people: ["Brian"], phones: ["07700 900456"])
        try processor.store.add([party, brian])

        for (text, photo) in [("remind me to invite Brian to the birthday party", nil as String?),
                              ("remind me to buy this from Amazon", arguments.count > 1 ? arguments[1] : nil)] {
            print("> \(text)\(photo.map { " + photo \($0)" } ?? "")")
            let started = Date()
            guard case .processed(let result) = try await processor.submit(text, source: photo == nil ? .text : .image, attachmentPath: photo, timeZone: timeZone)
            else { print("Not processed"); continue }
            for item in result.added {
                show(item)
                let enriched = await processor.enrich(item, region: Locale.current.region?.identifier)
                guard let e = enriched.enrichment else { continue }
                print("    title now: \(enriched.title)")
                print("    \(e.kind) \(e.status)\(e.failureReason.map { " (\($0))" } ?? "")")
                if let draft = e.draftText { print("    draft: \(draft)") }
                if let contact = e.contact { print("    contact: \(contact)") }
                let sources = e.relatedItemIds.compactMap { id in [party, brian].first { $0.id == id }?.title }
                if !sources.isEmpty { print("    based on: \(sources.joined(separator: "; "))") }
                if let identified = e.identified { print("    identified: \(identified)") }
                e.links.forEach { print("    link: \($0.title) (\($0.domain)) \($0.url)") }
                print("    price: \(e.price ?? "none")\(e.priceSource.map { " at \($0)" } ?? "")")
            }
            print("  (\(String(format: "%.1f", Date().timeIntervalSince(started)))s)\n")
        }

    case "photo":
        guard arguments.count >= 2 else { print("Give a photo file."); exit(1) }
        let url = URL(fileURLWithPath: arguments[1])
        guard let image = await ImagePreparation.prepare(url) else { print("Couldn't read \(url.path)."); exit(1) }
        print("On-device text:\n\(image.recognizedText ?? "(none)")\n")
        let text = arguments.dropFirst(2).joined(separator: " ")
        let started = Date()
        let result = try await ai.interpret(text, image: image, openItems: [], timeZone: timeZone)
        let added = ItemBuilder.makeItems(from: result, captureId: UUID(), now: .now, timeZone: timeZone)
        print("Added \(added.count) ✓ (\(String(format: "%.1f", Date().timeIntervalSince(started)))s)")
        added.forEach(show)

    default:
        try await submit("07700 900123")
        try await submit("call mom about sunday, renew car insurance before the 15th, buy milk and eggs, dentist next tuesday 3pm")

        print("— Later: questions for the next visit —")
        let asked = QuestionRules.forVisit(items, now: .now)
        asked.forEach { print("  \($0.clarificationQuestion ?? $0.title)") }
        let notify = QuestionRules.forNotificationNow(items)
        if let text = QuestionRules.notificationText(for: notify) {
            print("  Notification: \(text.title) — \(text.body)")
        }
        if let target = notify.first ?? asked.first, let index = items.firstIndex(where: { $0.id == target.id }) {
            print("  Reply: Raj, plumber")
            items[index] = try await ai.relabel(items[index], reply: "Raj, plumber", timeZone: timeZone)
            show(items[index])
        }
        print("")

        try await submit("what's the plumber's number?")
        try await submit("done milk")

        print("— Morning digest —")
        if let digest = Digest.build(items: items, now: .now, timeZone: timeZone) {
            print("  \(digest.summary)")
            (digest.overdue + digest.today).forEach { print("   · \($0.title)") }
        } else {
            print("  Nothing to report.")
        }
    }
} catch let error as AIError {
    print("AI error: \(error) (retryable: \(error.isRetryable))")
    exit(1)
}
