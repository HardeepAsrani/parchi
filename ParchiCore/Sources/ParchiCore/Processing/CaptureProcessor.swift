import Foundation

/// What happened to one capture.
public enum CaptureOutcome: Equatable, Sendable {
    /// The AI understood it, and the results are saved.
    case processed(CaptureResult)
    /// Saved, but not processed yet (offline, no API key, API busy). It will
    /// be retried later.
    case queued(captureId: UUID, reason: String)
    /// Saved, but processing failed for a reason a retry won't fix.
    case failed(captureId: UUID, reason: String)
}

public struct CaptureResult: Equatable, Sendable {
    public var captureId: UUID
    public var added: [Item]
    public var completed: [Item]
    public var answer: String?
    /// The saved items the answer came from ("Based on: …").
    public var answerSources: [Item]
    /// The input might have been a note rather than a question.
    public var questionCouldBeNote: Bool
    /// Sorted by Apple's on-device model, because OpenAI wasn't available.
    public var sortedOnDevice: Bool
    /// Open items the capture repeated ("milk" again), so nothing was added.
    public var alreadySaved: [Item]

    public init(
        captureId: UUID, added: [Item], completed: [Item], answer: String? = nil,
        answerSources: [Item] = [], questionCouldBeNote: Bool = false, sortedOnDevice: Bool = false,
        alreadySaved: [Item] = []
    ) {
        self.sortedOnDevice = sortedOnDevice
        self.alreadySaved = alreadySaved
        self.captureId = captureId
        self.added = added
        self.completed = completed
        self.answer = answer
        self.answerSources = answerSources
        self.questionCouldBeNote = questionCouldBeNote
    }

    /// e.g. "Added 4 items ✓", "Done: Milk ✓", or nil when there's nothing to
    /// confirm (only a question was asked).
    public var confirmation: String? {
        var parts: [String] = []
        if !added.isEmpty {
            parts.append("Added \(added.count) \(added.count == 1 ? "item" : "items")")
        }
        if !completed.isEmpty {
            parts.append("Done: " + completed.map(\.title).joined(separator: ", "))
        }
        if !alreadySaved.isEmpty {
            parts.append("Already on your list: " + alreadySaved.map(\.title).joined(separator: ", "))
        }
        if parts.isEmpty {
            return answer == nil ? "Nothing to add" : nil
        }
        return parts.joined(separator: " · ") + " ✓"
    }

    /// Whether there's anything Undo would change.
    public var canUndo: Bool { !added.isEmpty || !completed.isEmpty }
}

/// Runs one capture through Parchi: save it, ask the AI, save the results.
///
/// The raw capture is always saved first, so nothing is lost if the network
/// or the API fails; failed captures stay queued and are retried.
@MainActor
public final class CaptureProcessor {
    public let store: ParchiStore
    /// Nil until an API key is set. Captures are queued until then.
    public var ai: ParchiAI?
    /// Apple's on-device model, used when OpenAI can't be: no key, offline,
    /// or the service is down. Nil to never use it.
    public var fallback: (any LocalInterpreter)?
    /// Settings → Demo: use the on-device model even when OpenAI is available.
    public var preferOnDevice = false
    /// Captures being processed right now, so a retry doesn't run one twice.
    private var inFlight: Set<UUID> = []

    public init(store: ParchiStore, ai: ParchiAI?) {
        self.store = store
        self.ai = ai
    }

    /// Saves the text (and the path of an attached photo, already copied into
    /// `Attachments.folder`) as a capture, then processes it.
    public func submit(
        _ text: String, source: CaptureSource = .text, attachmentPath: String? = nil, id: UUID = UUID(),
        now: Date = .now, timeZone: TimeZone = .current
    ) async throws -> CaptureOutcome {
        let capture = Capture(
            id: id, createdAt: now, source: source, rawText: text, attachmentPath: attachmentPath,
            timeZone: timeZone.identifier
        )
        try store.add(capture)
        return await process(capture, now: now)
    }

    /// Retries every capture still waiting to be processed, oldest first.
    public func processPending() async throws -> [CaptureOutcome] {
        var outcomes: [CaptureOutcome] = []
        for capture in try store.pendingCaptures() {
            outcomes.append(await process(capture))
        }
        return outcomes
    }

    /// Takes back what a capture did: removes the items it added, reopens the
    /// items it completed, and marks the capture as undone. The raw text is kept.
    public func undo(_ result: CaptureResult, now: Date = .now) throws {
        try store.deleteItems(result.added.map(\.id))
        try store.update(result.completed.map { item in
            var reopened = item
            reopened.state = .open
            reopened.completedAt = nil
            reopened.updatedAt = now
            return reopened
        })
        if var capture = try store.capture(result.captureId) {
            capture.status = .undone
            try store.update(capture)
        }
    }

    /// Items whose drafting or lookup hasn't finished (e.g. offline), to retry.
    public func pendingEnrichments() throws -> [Item] {
        try store.items().filter { $0.enrichment?.status == .pending }
    }

    /// Does the legwork behind an item: drafts the message for a
    /// communication task, or finds links and a price for something to buy or
    /// book. Runs after the item is saved; if it fails, the plain item stays.
    /// `region` is the two-letter country code, for the right Amazon site.
    public func enrich(_ item: Item, region: String?, now: Date = .now) async -> Item {
        guard var enrichment = item.enrichment, enrichment.status != .done else { return item }
        var updated = item
        do {
            guard let ai else { throw AIError.missingAPIKey }
            switch enrichment.kind {
            case .draft:
                let related = Retrieval.related(to: item, in: try store.items())
                let output = try await ai.draft(item, related: related, now: now, timeZone: TimeZone(identifier: item.timeZone) ?? .current)
                let relatedIds = Set(related.map(\.id))
                enrichment.draftText = output.draftText?.trimmingCharacters(in: .whitespacesAndNewlines)
                enrichment.contact = output.contact
                // Only ids of items we actually sent count as sources.
                enrichment.relatedItemIds = output.usedItemIds.compactMap(UUID.init(uuidString:)).filter(relatedIds.contains)
                if let title = output.betterTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
                    updated.title = title
                }

            case .lookup:
                let output = try await ai.lookup(item, region: region)
                enrichment.identified = output.identified
                var links: [Enrichment.Link] = []
                if let amazon = AmazonLink.search(output.searchQuery, region: region) { links.append(amazon) }
                // Our own Amazon search link already covers Amazon; skip the
                // model's Amazon links and any repeats.
                for link in output.links.compactMap(Self.link)
                where !link.domain.hasPrefix("amazon.") && !links.contains(where: { $0.url == link.url }) && links.count < 4 {
                    links.append(link)
                }
                enrichment.links = links
                enrichment.price = output.price
                enrichment.priceSource = output.priceSource
            }
            enrichment.status = .done
            enrichment.checkedAt = now
            enrichment.failureReason = nil
        } catch let error as AIError where error.isRetryable || error == .missingAPIKey {
            enrichment.failureReason = "Will try again later."
        } catch {
            enrichment.status = .failed
            enrichment.failureReason = "\(error)"
        }
        updated.enrichment = enrichment
        updated.updatedAt = now
        try? store.update([updated])
        return updated
    }

    /// Keeps only real web links, and labels each with its domain.
    static func link(_ found: LookupOutput.FoundLink) -> Enrichment.Link? {
        guard let url = URL(string: found.url), let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http", let host = url.host()
        else { return nil }
        let domain = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        return Enrichment.Link(title: found.title, url: url.absoluteString, domain: domain)
    }

    /// "Save this as a note instead?": when an input was read as a question
    /// but was meant as something to keep, saves its text as a note item.
    public func saveAsNote(_ result: CaptureResult, now: Date = .now) throws -> Item? {
        guard let capture = try store.capture(result.captureId),
              let text = capture.rawText?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty
        else { return nil }
        let note = Item(
            captureId: capture.id, createdAt: now, type: .note, title: text,
            timeZone: capture.timeZone, confidence: 1
        )
        try store.add([note])
        return note
    }

    /// Saves the user's reply to a clarifying question ("Raj, plumber"). The
    /// AI re-sorts the item with it; if the AI isn't available, the reply is
    /// still saved as the item's label, so the answer is never lost.
    public func answerQuestion(_ item: Item, reply: String, now: Date = .now) async throws -> Item {
        let text = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return item }

        var updated: Item
        let labelOnly = ItemBuilder.apply(
            Relabel(type: item.type, title: item.title, label: text, details: nil, entities: .empty), to: item, now: now
        )
        if let ai {
            do {
                updated = try await ai.relabel(item, reply: text, now: now, timeZone: TimeZone(identifier: item.timeZone) ?? .current)
            } catch {
                updated = labelOnly
            }
        } else {
            updated = labelOnly
        }
        try store.update([updated])
        return updated
    }

    func process(_ capture: Capture, now: Date = .now) async -> CaptureOutcome {
        guard !inFlight.contains(capture.id) else {
            return .queued(captureId: capture.id, reason: "Already being processed")
        }
        inFlight.insert(capture.id)
        defer { inFlight.remove(capture.id) }

        do {
            return try await interpret(capture, now: now)
        } catch let error as AIError where error.isRetryable || error == .missingAPIKey {
            return .queued(captureId: capture.id, reason: describe(error))
        } catch {
            var failed = capture
            failed.status = .failed
            failed.failureReason = (error as? AIError).map(describe) ?? "\(error)"
            try? store.update(failed)
            return .failed(captureId: capture.id, reason: failed.failureReason ?? "")
        }
    }

    private func interpret(_ capture: Capture, now: Date) async throws -> CaptureOutcome {
        let timeZone = TimeZone(identifier: capture.timeZone) ?? .current
        let text = capture.rawText ?? ""
        let open = try store.openItems()

        // Relative dates ("tomorrow") resolve against when the user typed it,
        // even if a queued capture is processed later.
        // A photo is read fresh each time, so a queued capture still works.
        // If the file has gone, the capture is processed as text only.
        var image: ImageInput?
        if let path = capture.attachmentPath {
            image = await ImagePreparation.prepare(URL(fileURLWithPath: path))
        }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || image != nil else {
            throw AIError.invalidOutput("There was nothing to read: the photo couldn't be opened.")
        }
        var sortedOnDevice = false
        let interpretation: Interpretation
        if let ai, !preferOnDevice {
            do {
                interpretation = try await ai.interpret(
                    text, image: image, openItems: open, now: capture.createdAt, timeZone: timeZone
                )
            } catch let error as AIError where error.isRetryable {
                // Offline or the service is down: sort it on the Mac instead,
                // if possible. Otherwise it stays queued for later.
                guard let local = try await interpretOnDevice(text, image: image, at: capture.createdAt, timeZone: timeZone) else {
                    throw error
                }
                interpretation = local
                sortedOnDevice = true
            }
        } else {
            guard let local = try await interpretOnDevice(text, image: image, at: capture.createdAt, timeZone: timeZone) else {
                throw AIError.missingAPIKey
            }
            interpretation = local
            sortedOnDevice = true
        }

        let candidates = ItemBuilder.makeItems(from: interpretation, captureId: capture.id, now: now, timeZone: timeZone)
        let (added, alreadySaved) = Cleanup.removeDuplicates(candidates, openItems: open)
        try store.add(added)

        let completed = ItemBuilder.completedItems(ids: interpretation.completedItemIds, openItems: open).map { item in
            var done = item
            done.state = .done
            done.completedAt = now
            done.updatedAt = now
            return done
        }
        try store.update(completed)

        var answer: Answer?
        var sources: [Item] = []
        if let question = interpretation.question, let ai {
            let all = try store.items()
            // Items are already saved at this point, so a failed answer must
            // not fail (and later re-run) the whole capture: that would add
            // the items twice. Report it in the answer instead.
            do {
                answer = try await ai.answer(question, items: all, now: now, timeZone: timeZone)
            } catch let error as AIError {
                answer = Answer(answer: "Couldn't answer that right now. \(describe(error))", usedItemIds: [])
            }
            let used = Set(answer?.usedItemIds ?? [])
            sources = all.filter { used.contains($0.id.uuidString) }
        }

        var processed = capture
        processed.status = .processed
        processed.failureReason = nil
        try store.update(processed)

        return .processed(CaptureResult(
            captureId: capture.id, added: added, completed: completed, answer: answer?.answer,
            answerSources: sources, questionCouldBeNote: interpretation.question != nil && interpretation.questionCouldBeNote,
            sortedOnDevice: sortedOnDevice, alreadySaved: alreadySaved
        ))
    }

    /// Sorts the capture with the on-device model, or returns nil when that
    /// isn't possible or wise: no model, or an input it can't handle well (a
    /// question, or "done milk"), which then waits for OpenAI instead.
    private func interpretOnDevice(_ text: String, image: ImageInput?, at date: Date, timeZone: TimeZone) async throws -> Interpretation? {
        guard let fallback, fallback.unavailableReason == nil else { return nil }
        guard !Self.needsCloud(text) else { return nil }
        // The small model can't see images; give it the text read from one.
        let input = [text, image?.recognizedText ?? ""].filter { !$0.isEmpty }.joined(separator: "\n\n")
        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return try await fallback.interpret(input, now: date, timeZone: timeZone)
    }

    /// Questions and "done …" need saved items and judgement the on-device
    /// model doesn't have; they wait for OpenAI.
    static func needsCloud(_ text: String) -> Bool {
        let lower = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if lower.hasSuffix("?") { return true }
        let questionStarts = ["what ", "what's ", "whats ", "who ", "whose ", "when ", "where ", "which ", "how "]
        let doneStarts = ["done ", "bought ", "called ", "finished ", "got ", "completed ", "paid ", "sent "]
        return (questionStarts + doneStarts).contains { lower.hasPrefix($0) }
    }

    private func describe(_ error: AIError) -> String {
        switch error {
        case .missingAPIKey: "No API key yet. Add one in Settings."
        case .network: "Offline. Saved, and will be processed when you're back online."
        case .http(let status, _, let message) where status == 429 || status >= 500:
            "The AI service is busy (\(status)). Saved, and will be retried. \(message)"
        case .http(let status, _, let message): "The AI service refused the request (\(status)): \(message)"
        case .refusal: "The AI declined to process this."
        case .truncated: "The AI's answer was cut off."
        case .emptyResponse, .invalidOutput: "The AI's answer couldn't be read."
        }
    }
}
