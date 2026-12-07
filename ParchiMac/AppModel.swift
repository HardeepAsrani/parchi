import AppKit
import EventKit
import Foundation
import Observation
import ParchiCore
import ServiceManagement

/// The app's shared state: the database, the AI settings, Reminders, and what
/// the box is showing. `@Observable` makes SwiftUI views redraw when a
/// property they read changes.
@Observable
final class AppModel {
    /// What the box shows under the text field.
    enum Status: Equatable {
        case idle
        /// Saved, waiting for the AI.
        case working
        case done(CaptureResult)
        case message(String)
        /// An item was removed from the right-click menu; it can be undone.
        case removed(Item)
    }

    /// The one instance of the app's state. Spotlight and Siri actions (App
    /// Intents) run inside the app and reach it through this.
    static let shared = AppModel()

    /// Launched with `--snapshot <folder>` (Debug builds): draws the UI to
    /// images and quits, without touching the network or other apps.
    static let isSnapshotRun = CommandLine.arguments.contains("--snapshot")

    static let models = ["gpt-6-luna", "gpt-6.2-sol", "gpt-6.2-astra"]
    private static let apiKeyAccount = "openai-api-key"

    var status: Status = .idle
    /// A line about Reminders under the result, e.g. "3 added to Reminders".
    private(set) var remindersNote: String?
    private(set) var hasAPIKey = false
    private(set) var remindersAccess: RemindersSync.Access

    /// Settings → Demo: fill every part of the box with made-up content.
    var showSampleContent = UserDefaults.standard.bool(forKey: "showSampleContent") {
        didSet {
            if !Self.isSnapshotRun { UserDefaults.standard.set(showSampleContent, forKey: "showSampleContent") }
        }
    }
    /// The questions shown under the box on this visit (1, or 2 when several
    /// are waiting). Picked once when the box opens.
    private(set) var visitQuestions: [Item] = []
    private(set) var notificationPermission: Notifications.Permission = .notAsked
    /// The result of the last Settings → Demo button.
    private(set) var demoMessage: String?
    /// Every open item, for the overview in the box.
    private(set) var openEntries: [Overview.Entry] = []
    /// The "still want this?" check shown on this visit, if any.
    private(set) var staleItem: Item?
    /// Every saved item by id: the latest version, e.g. once a draft is ready.
    private(set) var itemsById: [UUID: Item] = [:]

    var visibleOpenEntries: [Overview.Entry] {
        showSampleContent ? SampleContent.openEntries : openEntries
    }

    var visibleQuestions: [Item] {
        showSampleContent ? [SampleContent.question] : visitQuestions
    }

    /// The morning digest card, shown when Parchi is opened from the digest
    /// notification.
    private(set) var shownDigest: Digest?
    private var digestOnNextOpen = false

    var visibleDigest: Digest? {
        showSampleContent ? SampleContent.digest : shownDigest
    }

    // Morning digest settings (Settings → General), kept in UserDefaults.
    var digestEnabled = UserDefaults.standard.object(forKey: "digestEnabled") as? Bool ?? true {
        didSet { UserDefaults.standard.set(digestEnabled, forKey: "digestEnabled") }
    }
    /// Minutes after midnight, e.g. 480 for 08:00.
    var digestMinutes = UserDefaults.standard.object(forKey: "digestMinutes") as? Int ?? 8 * 60 {
        didSet { UserDefaults.standard.set(digestMinutes, forKey: "digestMinutes") }
    }
    private var lastDigestDay: String? {
        get { UserDefaults.standard.string(forKey: "lastDigestDay") }
        set { UserDefaults.standard.set(newValue, forKey: "lastDigestDay") }
    }

    /// Open Parchi when you log in (Settings → General). `SMAppService` is
    /// Apple's way to register an app as a login item.
    var openAtLogin: Bool {
        get {
            _ = loginItemToggled
            return SMAppService.mainApp.status == .enabled
        }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                demoMessage = "Couldn't change the login item: \(error.localizedDescription)"
            }
            loginItemToggled.toggle()
        }
    }
    /// Changes whenever the login item is toggled, so views reading
    /// `openAtLogin` (which SwiftUI can't observe directly) redraw.
    private var loginItemToggled = false

    /// Which items go to Reminders (Settings → Reminders). Saved as JSON in
    /// UserDefaults, the standard place for small app settings.
    var reminderPolicy: ReminderPolicy = AppModel.loadReminderPolicy() {
        didSet {
            if let data = try? JSONEncoder().encode(reminderPolicy) {
                UserDefaults.standard.set(data, forKey: "reminderPolicy")
            }
        }
    }

    private static func loadReminderPolicy() -> ReminderPolicy {
        guard let data = UserDefaults.standard.data(forKey: "reminderPolicy"),
              let policy = try? JSONDecoder().decode(ReminderPolicy.self, from: data)
        else { return ReminderPolicy() }
        return policy
    }

    /// The OpenAI model to use. Remembered between launches.
    var model: String {
        didSet {
            UserDefaults.standard.set(model, forKey: "model")
            configureAI()
        }
    }

    /// Nil only if the database couldn't be opened.
    let processor: CaptureProcessor?
    let storageError: String?
    private let reminders = RemindersSync()
    private let calendar = CalendarSync()
    private(set) var calendarAccess: RemindersSync.Access = .notAsked
    let notifications = Notifications()
    /// Speech-to-text for the mic button.
    let voice = VoiceRecorder()
    /// Opens the box. Set by the app delegate once the menu bar icon exists.
    var openBox: (() -> Void)?
    /// Opens Parchi's Settings window. Set by the app delegate.
    var openSettings: (() -> Void)?

    /// When the last question notification went out (for the 3-hour gap).
    private var lastQuestionNotificationAt: Date? {
        get { UserDefaults.standard.object(forKey: "lastQuestionNotificationAt") as? Date }
        set { UserDefaults.standard.set(newValue, forKey: "lastQuestionNotificationAt") }
    }

    init() {
        model = UserDefaults.standard.string(forKey: "model") ?? OpenAIConfiguration.defaultModel
        remindersAccess = reminders.access
        calendarAccess = calendar.access
        do {
            processor = CaptureProcessor(store: ParchiStore(container: try ParchiStore.makeContainer()), ai: nil)
            storageError = nil
        } catch {
            processor = nil
            storageError = "Couldn't open Parchi's database: \(error.localizedDescription)"
        }
        processor?.fallback = onDevice
        processor?.preferOnDevice = preferOnDevice
        configureAI()
        refreshFromStore()
        if Self.isSnapshotRun { return }
        linkPhotosInReminders()
        retryPending()

        // Reminders posts this whenever its data changes, including when you
        // tick something off in the Reminders app or on your iPhone.
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.pullCompletionsFromReminders() }
        }

        // A reply typed into a question notification.
        notifications.onAnswer = { [weak self] id, reply in
            self?.answerQuestion(id: id, reply: reply)
        }
        startQuestionChecks()
    }

    // MARK: - API key

    func saveAPIKey(_ key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            Keychain.delete(Self.apiKeyAccount)
        } else {
            Keychain.save(trimmed, for: Self.apiKeyAccount)
        }
        configureAI()
        retryPending()
    }

    private func apiKey() -> String? {
        if let key = Keychain.read(Self.apiKeyAccount), !key.isEmpty { return key }
        #if DEBUG
        // While developing, a key can also come from the Xcode scheme's
        // environment variables (Product → Scheme → Edit Scheme → Run).
        if let key = ProcessInfo.processInfo.environment["OPENAI_API_KEY"], !key.isEmpty { return key }
        #endif
        return nil
    }

    /// Apple's on-device model, the fallback when OpenAI can't be used.
    let onDevice = OnDeviceAI()

    /// Nil when the on-device model is ready; otherwise why not.
    var onDeviceStatus: String? { onDevice.unavailableReason }

    /// Settings → Demo: sort with the on-device model even when OpenAI works.
    var preferOnDevice = UserDefaults.standard.bool(forKey: "preferOnDevice") {
        didSet {
            UserDefaults.standard.set(preferOnDevice, forKey: "preferOnDevice")
            processor?.preferOnDevice = preferOnDevice
            if !preferOnDevice { retryPending() }
        }
    }

    private func configureAI() {
        let key = apiKey()
        hasAPIKey = key != nil
        processor?.ai = key.map { ParchiAI(client: OpenAIClient(configuration: OpenAIConfiguration(apiKey: $0, model: model))) }
    }

    // MARK: - Capturing

    /// Photos and screenshots dropped on the box, or picked with the paperclip.
    /// Each image becomes its own capture; typed text goes with the first.
    func submitFiles(_ urls: [URL], text: String = "") {
        status = .working
        remindersNote = nil
        Task { await captureFiles(urls, text: text) }
    }

    /// Captures each photo in turn and returns what Parchi made of them.
    @discardableResult
    func captureFiles(_ urls: [URL], text: String = "") async -> String {
        let images = urls.filter(ImagePreparation.isImage)
        guard !images.isEmpty else {
            let message = "Only photos and screenshots can be added for now."
            status = .message(message)
            return message
        }
        var replies: [String] = []
        for (index, url) in images.enumerated() {
            let id = UUID()
            do {
                // Keep a copy, so the capture survives the original being moved.
                let path = try Attachments.copy(url, id: id)
                replies.append(await capture(index == 0 ? text : "", source: .image, attachmentPath: path, id: id))
            } catch {
                let message = "Couldn't add \(url.lastPathComponent): \(error.localizedDescription)"
                status = .message(message)
                replies.append(message)
            }
        }
        return replies.joined(separator: " ")
    }

    // MARK: - Photos

    /// The photo each photo capture kept, by capture id.
    private(set) var photoByCapture: [UUID: String] = [:]

    /// The photo an item was made from, if it still exists.
    func photoURL(forCapture id: UUID) -> URL? {
        guard let path = photoByCapture[id], FileManager.default.fileExists(atPath: path) else { return nil }
        return URL(fileURLWithPath: path)
    }

    /// Gives reminders made from a photo a link to it (also catches up ones
    /// made before photos were linked).
    private func linkPhotosInReminders() {
        let fromPhotos = itemsById.values.filter { $0.ekReminderId != nil && photoByCapture[$0.captureId] != nil }
        try? reminders.update(Array(fromPhotos), photoPaths: photoByCapture)
    }

    /// Opens the photo in Preview (or whatever app opens images).
    func openPhoto(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    func submit(_ text: String, source: CaptureSource = .text, attachmentPath: String? = nil, id: UUID = UUID()) {
        guard processor != nil else {
            status = .message(storageError ?? "Parchi's database isn't available.")
            return
        }
        status = .working
        remindersNote = nil
        Task {
            await capture(text, source: source, attachmentPath: attachmentPath, id: id)
        }
    }

    /// Runs one capture end to end and shows the result in the box. Returns a
    /// one-line summary, which Spotlight and Siri show as their reply.
    @discardableResult
    func capture(_ text: String, source: CaptureSource = .text, attachmentPath: String? = nil, id: UUID = UUID()) async -> String {
        guard let processor else { return storageError ?? "Parchi's database isn't available." }
        do {
            switch try await processor.submit(text, source: source, attachmentPath: attachmentPath, id: id) {
            case .processed(let result):
                status = .done(result)
                refreshFromStore()
                await syncToReminders(result, showNote: true)
                // Drafts and look-ups can take a while; don't hold up the reply.
                Task { await enrich(result.added) }
                return Self.summary(of: result)
            case .queued(_, let reason):
                status = .message("Saved ✓ \(reason)")
                return "Saved ✓ \(reason)"
            case .failed(_, let reason):
                status = .message("Saved, but couldn't sort it out: \(reason)")
                return "Saved, but couldn't sort it out: \(reason)"
            }
        } catch {
            status = .message("Couldn't save that: \(error.localizedDescription)")
            return "Couldn't save that: \(error.localizedDescription)"
        }
    }

    /// "Added 1 item ✓: Buy beer", or the answer to a question.
    static func summary(of result: CaptureResult) -> String {
        var parts: [String] = []
        if let confirmation = result.confirmation {
            let titles = result.added.map(\.title).joined(separator: ", ")
            parts.append(titles.isEmpty || !result.completed.isEmpty ? confirmation : "\(confirmation): \(titles)")
        }
        if let answer = result.answer { parts.append(answer) }
        return parts.joined(separator: " ")
    }

    func undo() {
        guard case .done(let result) = status, let processor else { return }
        do {
            // Look up the saved copies: they carry the Reminders identifiers
            // that were filled in after the result was shown.
            let ids = Set((result.added + result.completed).map(\.id))
            let saved = try processor.store.items().filter { ids.contains($0.id) }
            let addedIds = Set(result.added.map(\.id))
            try reminders.remove(saved.filter { addedIds.contains($0.id) })
            try calendar.remove(saved.filter { addedIds.contains($0.id) })
            try reminders.setCompleted(saved.filter { !addedIds.contains($0.id) }, false)

            try processor.undo(result)
            status = .message("Undone.")
            remindersNote = nil
            refreshFromStore()
        } catch {
            status = .message("Couldn't undo: \(error.localizedDescription)")
        }
    }

    /// "Save this as a note instead?" under an answer.
    func saveAsNote() {
        guard case .done(let result) = status, let processor else { return }
        do {
            if let note = try processor.saveAsNote(result) {
                status = .message("Saved as a note: \(note.title) ✓")
                refreshFromStore()
            }
        } catch {
            status = .message("Couldn't save the note: \(error.localizedDescription)")
        }
    }

    /// Called each time the box opens: clears the last result, catches up
    /// with Reminders, and picks this visit's questions.
    func boxOpened() {
        if digestOnNextOpen, let items = try? processor?.store.items() {
            shownDigest = Digest.build(items: items, now: .now, timeZone: .current)
            digestOnNextOpen = false
        } else {
            shownDigest = nil
        }
        if status != .working {
            status = .idle
            remindersNote = nil
        }
        remindersAccess = reminders.access
        calendarAccess = calendar.access
        pullCompletionsFromReminders()
        archiveIgnoredItems()
        refreshFromStore()
        pickVisitQuestions()
        pickStaleCheck()
    }

    // MARK: - Cleanup

    /// One "still want this?" check per visit, for the longest-untouched item.
    private func pickStaleCheck() {
        guard let store = processor?.store, let items = try? store.items(),
              let item = Cleanup.toNudge(items, now: .now)
        else {
            staleItem = nil
            return
        }
        let nudged = Cleanup.markNudged(item, now: .now)
        try? store.update([nudged])
        staleItem = nudged
    }

    func keepStaleItem() {
        guard let item = staleItem, let store = processor?.store else { return }
        try? store.update([Cleanup.keep(item, now: .now)])
        staleItem = nil
        refreshFromStore()
    }

    func archiveStaleItem() {
        guard let item = staleItem, let store = processor?.store else { return }
        try? store.update([Cleanup.archive(item, now: .now)])
        staleItem = nil
        status = .message("Archived “\(item.title)”. Parchi still remembers it if you ask.")
        refreshFromStore()
    }

    /// Archives items whose check was ignored for a week. Returns how many.
    @discardableResult
    private func archiveIgnoredItems(ignoringWait: Bool = false) -> Int {
        guard let store = processor?.store, let items = try? store.items() else { return 0 }
        let archived = Cleanup.toArchive(items, now: .now, ignoringWait: ignoringWait).map { Cleanup.archive($0, now: .now) }
        if !archived.isEmpty {
            try? store.update(archived)
            refreshFromStore()
        }
        return archived.count
    }

    /// Re-reads the saved items for the overview.
    private func refreshFromStore() {
        let items = (try? processor?.store.items()) ?? []
        openEntries = Overview.entries(items, now: .now, timeZone: .current)
        itemsById = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        photoByCapture = (try? processor?.store.photoPaths()) ?? [:]
    }

    // MARK: - Drafts and lookups

    /// The user's country, for the right Amazon site and prices.
    private var region: String? { Locale.current.region?.identifier }

    /// Drafts messages and looks things up for the items that asked for it,
    /// in the background after they're saved. Then updates their reminders.
    private func enrich(_ items: [Item]) async {
        guard let processor else { return }
        for item in items where item.enrichment?.status == .pending {
            let updated = await processor.enrich(item, region: region)
            try? reminders.update([updated], photoPaths: photoByCapture)
            try? calendar.update([updated], photoPaths: photoByCapture)
            refreshFromStore()
        }
    }

    /// Retries drafts and lookups that couldn't finish (e.g. offline).
    private func enrichPending() async {
        guard let processor, processor.ai != nil, let pending = try? processor.pendingEnrichments() else { return }
        await enrich(pending)
    }

    // MARK: - Questions ("ask later")

    /// Picks the questions for this visit and records them as asked: if the
    /// user ignores them, they count as ignored.
    private func pickVisitQuestions() {
        guard let store = processor?.store, let items = try? store.items() else { return }
        let now = Date.now
        let asked = QuestionRules.forVisit(items, now: now).map { QuestionRules.markAsked($0, now: now) }
        try? store.update(asked)
        visitQuestions = asked
    }

    /// Saves the reply to a question, from the box or a notification.
    func answerQuestion(id: UUID, reply: String) {
        guard let processor else { return }
        visitQuestions.removeAll { $0.id == id }
        Task {
            do {
                guard let item = try processor.store.items().first(where: { $0.id == id }) else { return }
                let updated = try await processor.answerQuestion(item, reply: reply)
                try? reminders.update([updated], photoPaths: photoByCapture)
                try? calendar.update([updated], photoPaths: photoByCapture)
                status = .message("Got it: \(updated.title) ✓")
                refreshFromStore()
            } catch {
                status = .message("Couldn't save that answer: \(error.localizedDescription)")
            }
        }
    }

    /// Hides the question for this visit. It already counts as asked once.
    func skipQuestion(id: UUID) {
        visitQuestions.removeAll { $0.id == id }
    }

    /// Every 5 minutes, checks whether the morning digest is due, and whether
    /// it's a good moment for a question notification (usually it isn't).
    private func startQuestionChecks() {
        Task { [weak self] in
            while true {
                guard let self else { return }
                await self.sendDigestIfDue()
                await self.sendQuestionNotification(ignoringLimits: false)
                self.archiveIgnoredItems()
                try? await Task.sleep(for: .seconds(5 * 60))
            }
        }
    }

    /// The next time the box opens, show the digest card (the user clicked
    /// the digest notification).
    func showDigestOnNextOpen() {
        digestOnNextOpen = true
    }

    private func sendDigestIfDue() async {
        let now = Date.now
        guard DigestSchedule.isDue(now: now, hour: digestMinutes / 60, minute: digestMinutes % 60,
                                   lastSentDay: lastDigestDay, enabled: digestEnabled, timeZone: .current)
        else { return }
        // Counted as sent even when there's nothing to say: it's checked once a day.
        lastDigestDay = DigestSchedule.dayKey(now, timeZone: .current)
        await sendDigest()
    }

    /// Builds and sends the digest. Returns what happened, for the demo button.
    @discardableResult
    private func sendDigest() async -> String {
        guard let items = try? processor?.store.items() else { return "Parchi's database isn't available." }
        guard let digest = Digest.build(items: items, now: .now, timeZone: .current) else {
            return "Nothing to report today (nothing due, overdue or waiting for an answer), so no digest is sent."
        }
        guard await notifications.requestPermission() else {
            notificationPermission = await notifications.permission()
            return "Notifications are off for Parchi. Turn them on in Settings → Questions."
        }
        do {
            try await notifications.sendDigest(digest)
            return "Sent: “\(digest.summary)” Click the notification to see the digest in the box."
        } catch {
            return "Couldn't send the digest: \(error.localizedDescription)"
        }
    }

    /// Sends one grouped notification for the questions that are due.
    /// Returns a short description of what happened, for the demo buttons.
    @discardableResult
    private func sendQuestionNotification(ignoringLimits: Bool) async -> String {
        guard let store = processor?.store, let items = try? store.items() else { return "Parchi's database isn't available." }
        let now = Date.now
        let due = ignoringLimits
            ? QuestionRules.forNotificationNow(items)
            : QuestionRules.forNotification(items, lastNotificationAt: lastQuestionNotificationAt, now: now, timeZone: .current)
        guard !due.isEmpty else {
            return "Nothing to ask about. Paste a phone number or a link on its own first, then try again."
        }
        guard await notifications.requestPermission() else {
            notificationPermission = await notifications.permission()
            return "Notifications are off for Parchi. Turn them on in Settings → Questions."
        }
        notificationPermission = .allowed
        do {
            try await notifications.sendQuestions(due)
        } catch {
            return "Couldn't send the notification: \(error.localizedDescription)"
        }
        try? store.update(due.map { QuestionRules.markAsked($0, now: now) })
        lastQuestionNotificationAt = now
        return "Sent a notification about \(due.count == 1 ? "1 item" : "\(due.count) items")."
    }

    func refreshNotificationPermission() {
        Task { notificationPermission = await notifications.permission() }
    }

    func requestNotificationPermission() {
        Task {
            _ = await notifications.requestPermission()
            notificationPermission = await notifications.permission()
        }
    }

    func openNotificationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Demo triggers (Settings → Demo)

    /// "Skip ahead to later": sends the question notification now, ignoring
    /// the 1-hour wait, the 3-hour gap and the daytime-only rule.
    func demoSendQuestionNotification() {
        demoMessage = nil
        Task { demoMessage = await sendQuestionNotification(ignoringLimits: true) }
    }

    /// Sends the morning digest now, whatever the time.
    func demoSendDigest() {
        demoMessage = nil
        Task { demoMessage = await sendDigest() }
    }

    /// Opens the box and adds a made-up photo of a parking ticket.
    func demoAddParkingTicket() {
        demoPhoto(try DemoImages.parkingTicket(), text: "", name: "parking ticket")
    }

    /// Drops a made-up photo on the box, and reports what Parchi made of it
    /// here too, in case the box has closed.
    private func demoPhoto(_ make: @autoclosure () throws -> URL, text: String, name: String) {
        let url: URL
        do {
            url = try make()
        } catch {
            demoMessage = "Couldn't make the sample photo: \(error.localizedDescription)"
            return
        }
        demoMessage = "Reading the sample \(name)…"
        openBox?()
        status = .working
        remindersNote = nil
        Task {
            let reply = await captureFiles([url], text: text)
            demoMessage = "Parchi made: \(reply) Open the box to see it with the photo; click the photo to open it."
        }
    }

    /// Saves two items the birthday-invite demo draws on: the party, and
    /// Brian's number. Then "remind me to invite Brian to the birthday party"
    /// gets a drafted invite with the details.
    func demoLoadPartyExample() {
        guard let store = processor?.store else { return }
        let existing = Set(((try? store.items()) ?? []).map(\.title))
        let calendar = Calendar.current
        // Next Saturday, 7pm.
        let saturday = calendar.nextDate(after: .now, matching: DateComponents(hour: 19, weekday: 7), matchingPolicy: .nextTime) ?? .now
        let capture = UUID()
        let created = calendar.date(byAdding: .day, value: -9, to: .now) ?? .now
        var party = Item(
            captureId: capture, createdAt: created, type: .reminder,
            title: "Maya's 30th birthday party", details: "At The Crown, 7pm",
            dueDate: saturday, dueHasTime: true, timeZone: TimeZone.current.identifier
        )
        party.entities = Entities(people: ["Maya"], places: ["The Crown"])
        var brian = Item(
            captureId: capture, createdAt: created, type: .contact, title: "Brian: 07700 900456",
            timeZone: TimeZone.current.identifier, label: "Brian, friend"
        )
        brian.entities = Entities(people: ["Brian"], phones: ["07700 900456"])
        let new = [party, brian].filter { !existing.contains($0.title) }
        try? store.add(new)
        refreshFromStore()
        demoMessage = "Saved Maya's 30th (next Saturday, 7pm, The Crown) and Brian's number. Now type in the box: “remind me to invite Brian to the birthday party”."
    }

    /// Opens the box and adds a made-up book cover with "buy this from Amazon".
    func demoAddBookCover() {
        demoPhoto(try DemoImages.bookCover(), text: "remind me to buy this from Amazon", name: "book cover")
    }

    /// Makes an undated item look untouched for 20 days, so the next time the
    /// box opens it asks "still want this?". Adds a sample book if needed.
    func demoMakeStale() {
        guard let store = processor?.store, let items = try? store.items() else { return }
        let undated: Item? = items.first { candidate in
            let isOpen = candidate.state == .open
            let hasNoDate = candidate.dueDate == nil && candidate.remindAt == nil
            return isOpen && hasNoDate && Cleanup.staleTypes.contains(candidate.type)
        }
        var item: Item = undated ?? Item(
            captureId: UUID(), createdAt: .now, type: .readLater, title: "Read Project Hail Mary",
            timeZone: TimeZone.current.identifier
        )
        let isNew = !items.contains { $0.id == item.id }
        item.updatedAt = Date.now.addingTimeInterval(-20 * 24 * 60 * 60)
        item.staleNudgedAt = nil
        if isNew { try? store.add([item]) } else { try? store.update([item]) }
        refreshFromStore()
        demoMessage = "“\(item.title)” now looks untouched for 20 days. Open the box (⌃⌥Space): Parchi asks whether you still want it."
    }

    /// Archives every item whose "still want this?" check was ignored, without
    /// waiting the week.
    func demoArchiveIgnored() {
        let count = archiveIgnoredItems(ignoringWait: true)
        demoMessage = count == 0
            ? "Nothing to archive. Use “Make an item stale”, open the box, ignore the check, then try again."
            : "Archived \(count) \(count == 1 ? "item" : "items"). Ask about \(count == 1 ? "it" : "them") in the box: archived items are still remembered."
    }

    /// Runs the "Add to Parchi" action the way Spotlight and Siri do.
    func demoRunAddToParchi() {
        demoMessage = "Running “Add to Parchi: Buy beer”…"
        Task {
            let reply = await capture("Buy beer")
            demoMessage = "Spotlight would reply: “\(reply)”"
        }
    }

    /// Opens the box and adds an event, as if typed.
    func demoAddEvent() {
        demoMessage = "Adding “Movie on Saturday at 5pm at the Odeon”…"
        openBox?()
        status = .working
        remindersNote = nil
        Task {
            let reply = await capture("Movie on Saturday at 5pm at the Odeon")
            demoMessage = "Parchi made: \(reply) Open Calendar to see it in the “\(CalendarSync.calendarName)” calendar."
        }
    }

    /// Opens the box and asks a question, as if typed.
    func demoAsk() {
        demoMessage = "Asking “what's the plumber's number?”…"
        openBox?()
        status = .working
        remindersNote = nil
        Task {
            let reply = await capture("what's the plumber's number?")
            demoMessage = "Parchi answered: \(reply)"
        }
    }

    /// Opens the box and starts listening, as if the mic was clicked.
    func demoStartVoice() {
        demoMessage = nil
        openBox?()
        Task { await voice.start() }
    }

    /// Makes asked or ignored questions askable again, so the next time the
    /// box opens it asks them.
    func demoMakeQuestionsDue() {
        guard let store = processor?.store, let items = try? store.items() else { return }
        let reset = QuestionRules.resetAsked(items)
        try? store.update(reset)
        let waiting = QuestionRules.pending((try? store.items()) ?? []).count
        demoMessage = waiting == 0
            ? "No questions are waiting. Paste a phone number or a link on its own first."
            : "\(waiting) \(waiting == 1 ? "question is" : "questions are") ready. Open the box (⌃⌥Space) to see them."
    }

    /// Processes captures saved while offline or before a key was set.
    func retryPending() {
        guard let processor, processor.ai != nil || onDevice.unavailableReason == nil else { return }
        Task {
            let outcomes = (try? await processor.processPending()) ?? []
            for case .processed(let result) in outcomes {
                await syncToReminders(result, showNote: false)
            }
            refreshFromStore()
            await enrichPending()
        }
    }

    // MARK: - Reminders

    /// Shows the macOS permission prompt (Settings → Reminders).
    func requestRemindersAccess() {
        Task {
            _ = await reminders.requestAccess()
            remindersAccess = reminders.access
        }
    }

    func openRemindersPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Adds the result's scheduled items to Reminders and ticks off the
    /// completed ones. Items stay in Parchi whatever happens here.
    /// Adds the result's items to Reminders and Calendar (as Settings →
    /// Reminders & Calendar says), and ticks off completed ones. Items stay
    /// in Parchi whatever happens here.
    private func syncToReminders(_ result: CaptureResult, showNote: Bool) async {
        guard let store = processor?.store else { return }
        let policy = reminderPolicy
        var notes: [String] = []

        let routed = result.added.filter { policy.list(for: $0) != nil }
        do {
            let linked = try await reminders.add(result.added, policy: policy, photoPaths: photoByCapture)
            try store.update(linked)
            let completed = try store.items().filter { item in result.completed.contains { $0.id == item.id } }
            try reminders.setCompleted(completed, true)
            remindersAccess = reminders.access
            if !routed.isEmpty && remindersAccess == .denied {
                notes.append("Reminders access is off, so these stay in Parchi only. Turn it on in Settings → Reminders & Calendar.")
            } else if !linked.isEmpty {
                let lists = Set(linked.compactMap { policy.list(for: $0) }).map {
                    $0 == .shopping ? RemindersSync.shoppingListName : RemindersSync.listName
                }.sorted()
                let names = lists.map { "“\($0)”" }.joined(separator: " and ")
                notes.append("\(linked.count) added to Reminders (\(names))")
            }
        } catch {
            notes.append("Couldn't add to Reminders: \(error.localizedDescription)")
        }

        let events = result.added.filter { policy.goesToCalendar($0) }
        if !events.isEmpty {
            do {
                let linked = try await calendar.add(events, policy: policy, photoPaths: photoByCapture)
                try store.update(linked)
                calendarAccess = calendar.access
                if calendarAccess == .denied {
                    notes.append("Calendar access is off, so events stay in Parchi only. Turn it on in Settings → Reminders & Calendar.")
                } else if !linked.isEmpty {
                    notes.append("\(linked.count) added to Calendar (“\(CalendarSync.calendarName)”)")
                }
            } catch {
                notes.append("Couldn't add to Calendar: \(error.localizedDescription)")
            }
        }

        refreshFromStore()
        if showNote && !notes.isEmpty { remindersNote = notes.joined(separator: " · ") }
    }

    func requestCalendarAccess() {
        Task {
            _ = await calendar.requestAccess()
            calendarAccess = calendar.access
        }
    }

    func openCalendarPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Removing one item

    /// Deletes an item (right-click → Remove), with its reminder or event.
    func removeItem(_ item: Item) {
        guard let store = processor?.store else { return }
        let saved = itemsById[item.id] ?? item
        _ = try? reminders.remove([saved])
        _ = try? calendar.remove([saved])
        do {
            try store.deleteItems([saved.id])
        } catch {
            status = .message("Couldn't remove “\(saved.title)”: \(error.localizedDescription)")
            return
        }
        visitQuestions.removeAll { $0.id == saved.id }
        if staleItem?.id == saved.id { staleItem = nil }
        status = .removed(saved)
        refreshFromStore()
    }

    /// Puts a removed item back, with a new reminder or event if it had one.
    func undoRemove() {
        guard case .removed(let item) = status, let store = processor?.store else { return }
        var restored = item
        restored.ekReminderId = nil
        restored.ekEventId = nil
        do {
            try store.add([restored])
        } catch {
            status = .message("Couldn't put it back: \(error.localizedDescription)")
            return
        }
        status = .message("Put back “\(restored.title)”.")
        refreshFromStore()
        let wasLinked = item.ekReminderId != nil || item.ekEventId != nil
        if wasLinked {
            Task { await syncToReminders(CaptureResult(captureId: restored.captureId, added: [restored], completed: []), showNote: false) }
        }
    }

    // MARK: - Clear everything

    /// Deletes everything Parchi has saved, and everything it put in other
    /// apps: its reminders and events (and its lists and calendar, if that
    /// leaves them empty), its photos and its notifications. Keeps the API key
    /// and settings. Returns what was removed.
    func clearEverything() async -> String {
        guard let store = processor?.store, let items = try? store.items() else {
            return "Parchi's database isn't available."
        }
        var problems: [String] = []

        var removedReminders = 0
        do { removedReminders = try reminders.remove(items.filter { $0.ekReminderId != nil }) } catch {
            problems.append("Some reminders couldn't be removed: \(error.localizedDescription)")
        }
        var removedEvents = 0
        do { removedEvents = try calendar.remove(items.filter { $0.ekEventId != nil }) } catch {
            problems.append("Some events couldn't be removed: \(error.localizedDescription)")
        }
        if reminders.access != .granted && items.contains(where: { $0.ekReminderId != nil }) {
            problems.append("Reminders access is off, so Parchi's reminders were left in Reminders.")
        }
        if calendar.access != .granted && items.contains(where: { $0.ekEventId != nil }) {
            problems.append("Calendar access is off, so Parchi's events were left in Calendar.")
        }
        await reminders.removeEmptyLists()
        calendar.removeCalendarIfEmpty()

        let photos = (try? FileManager.default.contentsOfDirectory(atPath: Attachments.folder.path))?.count ?? 0
        try? FileManager.default.removeItem(at: Attachments.folder)
        do {
            try store.deleteAll()
        } catch {
            problems.append("Parchi's own data couldn't be deleted: \(error.localizedDescription)")
        }
        notifications.removeAll()
        lastQuestionNotificationAt = nil
        lastDigestDay = nil

        status = .idle
        remindersNote = nil
        visitQuestions = []
        staleItem = nil
        shownDigest = nil
        refreshFromStore()

        let summary = "Cleared \(items.count) \(items.count == 1 ? "item" : "items"), \(removedReminders) \(removedReminders == 1 ? "reminder" : "reminders"), \(removedEvents) \(removedEvents == 1 ? "event" : "events") and \(photos) \(photos == 1 ? "photo" : "photos")."
        return ([summary] + problems).joined(separator: " ")
    }

    /// Marks items done in Parchi when they were ticked off in Reminders.
    private func pullCompletionsFromReminders() {
        guard let store = processor?.store, let open = try? store.openItems() else { return }
        let ticked = reminders.itemsCompletedInReminders(open).map { item in
            var done = item
            done.state = .done
            done.completedAt = .now
            done.updatedAt = .now
            return done
        }
        if !ticked.isEmpty {
            try? store.update(ticked)
            refreshFromStore()
        }
    }
}
