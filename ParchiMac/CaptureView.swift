import AppKit
import ParchiCore
import SwiftUI

/// The one box. Type or paste, press Return, done.
///
/// Top to bottom:
/// 1. the input, with the paperclip, mic and Settings
/// 2. what the last capture did ("Added 4 items", Undo), or an answer
/// 3. what needs you: a quick question, a "still want this?" check
/// 4. the morning digest, when opened from its notification
/// 5. everything still open
/// 6. a footer with keyboard hints
struct CaptureView: View {
    /// How tall the box's content may grow before it scrolls. (Snapshots
    /// raise it to show everything.)
    static var maxContentHeight: CGFloat = 560

    let model: AppModel
    /// Closes the popover. Passed in by `StatusBarController`.
    let close: () -> Void

    @State private var text = ""
    @State private var isDropTargeted = false
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            inputRow
                .padding(.horizontal, 16)
                .padding(.vertical, 14)

            banners

            Divider()
            ScrollView {
                content
                    .padding(12)
            }
            // Grow with the content, up to most of the screen; scroll after.
            .frame(maxHeight: Self.maxContentHeight)
            .fixedSize(horizontal: false, vertical: true)

            Divider()
            footer
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
        }
        .frame(width: 420)
        // Drag photos or screenshots onto the box.
        .dropDestination(for: URL.self) { urls, _ in
            model.submitFiles(urls, text: text.trimmingCharacters(in: .whitespacesAndNewlines))
            text = ""
            return true
        } isTargeted: { isDropTargeted = $0 }
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [6]))
                    .background(Color.accentColor.opacity(0.08))
                    .overlay(Label("Drop to add", systemImage: "photo.badge.plus").font(.headline))
                    .padding(6)
            }
        }
        .onAppear { isFocused = true }
        // While listening, show the words in the box as they're heard.
        .onChange(of: model.voice.transcript) { _, heard in
            if model.voice.isRecording { text = heard }
        }
        // Escape closes the box.
        .onExitCommand(perform: close)
        // Right-click → Remove on any item row.
        .environment(\.removeItem, ItemRemover(remove: model.removeItem))
        .animation(.easeOut(duration: 0.15), value: model.status)
    }

    // MARK: - Input

    private var inputRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            // `axis: .vertical` lets the box grow for long brain dumps.
            // Return submits; Option-Return adds a new line.
            TextField("Dump anything…", text: $text, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.title2)
                .lineLimit(1...8)
                .focused($isFocused)
                .onSubmit(submit)

            HStack(spacing: 10) {
                Button(action: pickFiles) {
                    Image(systemName: "paperclip")
                }
                .help("Add a photo or screenshot")

                Button(action: toggleVoice) {
                    Image(systemName: model.voice.isRecording ? "mic.fill" : "mic")
                        .foregroundStyle(model.voice.isRecording ? Color.red : Color.secondary)
                        .symbolEffect(.pulse, isActive: model.voice.isRecording)
                }
                .help(model.voice.isRecording ? "Stop and add (or press Return)" : "Speak instead of typing")

                Button {
                    close()
                    model.openSettings?()
                } label: {
                    Image(systemName: "gearshape")
                }
                .help("Settings")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .imageScale(.large)
        }
    }

    /// Short notes under the input: listening, downloading, missing key.
    @ViewBuilder
    private var banners: some View {
        let voice = voiceBanner
        if voice != nil || !model.hasAPIKey {
            VStack(alignment: .leading, spacing: 6) {
                if let voice { voice }
                if !model.hasAPIKey {
                    Label("Add your OpenAI API key in Settings. Until then, captures are saved and wait.", systemImage: "key")
                        .foregroundStyle(.orange)
                }
            }
            .font(.caption)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.bottom, 10)
        }
    }

    private var voiceBanner: AnyView? {
        switch model.voice.state {
        case .idle:
            return nil
        case .preparing(let message):
            return AnyView(HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(message).foregroundStyle(.secondary)
            })
        case .recording:
            return AnyView(Label("Listening… click the mic or press Return when you're done.", systemImage: "waveform")
                .foregroundStyle(.red))
        case .failed(let message):
            return AnyView(Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.orange))
        }
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        VStack(alignment: .leading, spacing: 12) {
            statusCard

            ForEach(model.visibleQuestions) { question in
                QuestionCard(
                    question: question,
                    answer: { model.answerQuestion(id: question.id, reply: $0) },
                    skip: { model.skipQuestion(id: question.id) }
                )
            }

            if let stale = model.staleItem {
                Card(tint: .orange) {
                    SectionHeader(title: "Still want this?", systemImage: "archivebox", tint: .orange)
                    ItemRow(item: stale)
                    HStack {
                        Text(Cleanup.nudgeQuestion(for: stale))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Archive", action: model.archiveStaleItem)
                        Button("Keep", action: model.keepStaleItem)
                            .buttonStyle(.borderedProminent)
                    }
                    .controlSize(.small)
                }
            }

            if let digest = model.visibleDigest {
                DigestCard(digest: digest)
            }

            if !model.visibleOpenEntries.isEmpty {
                OpenSection(
                    entries: model.visibleOpenEntries,
                    item: { model.itemsById[$0] },
                    photo: { model.photoURL(forCapture: $0.captureId) },
                    openPhoto: model.openPhoto
                )
            } else if model.status == .idle && model.visibleQuestions.isEmpty && model.staleItem == nil && model.visibleDigest == nil {
                emptyState
            }
        }
    }

    /// What the last capture did.
    @ViewBuilder
    private var statusCard: some View {
        switch model.status {
        case .idle:
            if model.showSampleContent {
                ResultCard(result: SampleContent.result, model: model, undo: {}, saveAsNote: {})
            }

        case .working:
            Card {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Saved. Sorting it out…")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

        case .done(let result):
            ResultCard(result: result, model: model, undo: model.undo, saveAsNote: model.saveAsNote)

        case .message(let message):
            Card {
                Label(message, systemImage: "info.circle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

        case .removed(let item):
            Card {
                HStack(spacing: 6) {
                    Image(systemName: "trash.circle.fill")
                        .foregroundStyle(.secondary)
                    Text("Removed “\(item.title)”")
                        .font(.callout)
                        .lineLimit(1)
                    Spacer()
                    Button("Undo", action: model.undoRemove)
                        .controlSize(.small)
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(nsImage: Logo.appIcon)
                    .resizable()
                    .frame(width: 28, height: 28)
                Text("Nothing open. Try:")
                    .font(.callout.weight(.medium))
            }
            Group {
                Text("“call mom about sunday, renew insurance before the 15th, buy milk”")
                Text("a phone number or link on its own, a photo of a letter")
                Text("“what's the plumber's number?” or “done milk”")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 6)
        .padding(.horizontal, 4)
    }

    private var footer: some View {
        HStack(spacing: 14) {
            KeyHint(key: "↩", label: "Add")
            KeyHint(key: "⌥↩", label: "New line")
            Label("Drop photos", systemImage: "photo")
            Spacer()
            KeyHint(key: "⌃⌥Space", label: "Open")
        }
        .font(.caption)
        .foregroundStyle(.tertiary)
    }

    // MARK: - Actions

    /// Paperclip button: the standard macOS file picker, images only.
    private func pickFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.image]
        panel.message = "Choose photos or screenshots to add to Parchi"
        // The popover would close when the panel opens; bring Parchi forward.
        NSApp.activate()
        guard panel.runModal() == .OK else { return }
        model.submitFiles(panel.urls, text: text.trimmingCharacters(in: .whitespacesAndNewlines))
        text = ""
    }

    /// Mic button: start listening, or stop and add what was said.
    private func toggleVoice() {
        if model.voice.isRecording {
            Task {
                let spoken = await model.voice.stop()
                text = ""
                if !spoken.isEmpty { model.submit(spoken, source: .voice) }
            }
        } else {
            text = ""
            Task { await model.voice.start() }
        }
    }

    private func submit() {
        // Return while listening means "done talking".
        if model.voice.isRecording {
            toggleVoice()
            return
        }
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return }
        text = ""
        model.submit(input)
    }
}

// MARK: - Result

/// What a capture did: "Added 4 items" with Undo and the items, or the
/// answer to a question; then the photo, drafts and look-ups, and where
/// things went (Reminders, Calendar).
private struct ResultCard: View {
    let result: CaptureResult
    let model: AppModel
    let undo: () -> Void
    let saveAsNote: () -> Void

    var body: some View {
        Card {
            if let confirmation = result.confirmation {
                HStack(spacing: 6) {
                    Image(systemName: result.added.isEmpty && result.completed.isEmpty ? "equal.circle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text(confirmation.replacingOccurrences(of: " ✓", with: ""))
                        .font(.callout.weight(.semibold))
                    Spacer()
                    if result.canUndo {
                        Button("Undo", action: undo)
                            .controlSize(.small)
                    }
                }
                ForEach(result.added.prefix(5)) { item in
                    ItemRow(item: model.itemsById[item.id] ?? item)
                }
                if result.added.count > 5 {
                    Text("and \(result.added.count - 5) more")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if let answer = result.answer {
                if result.confirmation != nil { Divider() }
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "text.bubble.fill")
                        .foregroundStyle(Color.accentColor)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(answer)
                            .font(.body)
                            .textSelection(.enabled)
                        if !result.answerSources.isEmpty {
                            Text("Based on: " + result.answerSources.map(\.title).joined(separator: "; "))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if result.questionCouldBeNote {
                            Button("Save this as a note instead?", action: saveAsNote)
                                .buttonStyle(.link)
                                .font(.caption)
                        }
                    }
                    Spacer(minLength: 4)
                    CopyButton(text: answer)
                }
            }

            if let photo = model.photoURL(forCapture: result.captureId) {
                PhotoThumbnail(url: photo, open: { model.openPhoto(photo) })
            }

            // Drafts and look-ups arrive a moment later, in the background.
            ForEach(result.added.compactMap { model.itemsById[$0.id] }.filter { $0.enrichment != nil }) { item in
                if let enrichment = item.enrichment {
                    EnrichmentView(enrichment: enrichment, item: { model.itemsById[$0] })
                }
            }

            if result.sortedOnDevice || model.remindersNote != nil {
                VStack(alignment: .leading, spacing: 3) {
                    if result.sortedOnDevice {
                        Label("Sorted on this Mac by Apple's on-device model", systemImage: "laptopcomputer")
                    }
                    if let note = model.remindersNote {
                        Label(note, systemImage: "arrow.up.forward.app")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Open items

/// Everything still open: overdue first, then by date, then undated. Read-only;
/// it's a glance, not a task manager. The header folds it away.
private struct OpenSection: View {
    let entries: [Overview.Entry]
    let item: (UUID) -> Item?
    /// The photo an item was made from, if any.
    let photo: (Item) -> URL?
    let openPhoto: (URL) -> Void
    /// The row whose draft or links are shown.
    @State private var expanded: UUID?
    /// `@AppStorage` keeps these between launches (in UserDefaults).
    @AppStorage("overviewExpanded") private var isExpanded = true
    @AppStorage("overviewShowAll") private var showAll = false
    private let shortLength = 6

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                isExpanded.toggle()
            } label: {
                SectionHeader(title: "Open · \(entries.count)", systemImage: "tray.full") {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                ForEach(showAll ? entries : Array(entries.prefix(shortLength))) { entry in
                    row(entry)
                }
                if entries.count > shortLength {
                    Button(showAll ? "Show less" : "Show all \(entries.count)") { showAll.toggle() }
                        .buttonStyle(.link)
                        .font(.caption)
                }
            }
        }
        .padding(.horizontal, 4)
    }

    private func row(_ entry: Overview.Entry) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ItemRow(item: entry.item, overdue: entry.isOverdue) {
                if let url = photo(entry.item) {
                    Button { openPhoto(url) } label: { Image(systemName: "photo") }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                        .help("Open the photo this came from")
                }
                if let enrichment = entry.item.enrichment, enrichment.status == .done {
                    // Click to show the draft or links.
                    Button {
                        expanded = expanded == entry.id ? nil : entry.id
                    } label: {
                        Image(systemName: enrichment.kind == .draft ? "envelope" : "link")
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(expanded == entry.id ? Color.accentColor : Color.secondary)
                    .help(enrichment.kind == .draft ? "Show the drafted message" : "Show links and price")
                }
            }
            if expanded == entry.id, let enrichment = entry.item.enrichment {
                EnrichmentView(enrichment: enrichment, item: item)
                    .padding(.leading, 32)
            }
        }
    }
}

// MARK: - Question

/// One question about something Parchi couldn't make sense of. Answer it or
/// ignore it; capture is never blocked.
private struct QuestionCard: View {
    let question: Item
    let answer: (String) -> Void
    let skip: () -> Void
    @State private var reply = ""

    var body: some View {
        Card(tint: .accentColor) {
            SectionHeader(title: "Quick question", systemImage: "questionmark.bubble.fill", tint: .accentColor)
            Text(question.clarificationQuestion ?? "What's “\(question.title)”?")
                .font(.callout.weight(.medium))
            HStack(spacing: 8) {
                TextField("e.g. Raj, plumber", text: $reply)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(save)
                Button("Save", action: save)
                    .buttonStyle(.borderedProminent)
                    .disabled(reply.trimmingCharacters(in: .whitespaces).isEmpty)
                Button("Skip", action: skip)
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
            }
            .controlSize(.small)
        }
    }

    private func save() {
        let text = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        answer(text)
    }
}

// MARK: - Digest

/// The morning summary, shown when the user opens Parchi from its notification.
private struct DigestCard: View {
    let digest: Digest

    var body: some View {
        Card(tint: .yellow) {
            SectionHeader(title: "This morning", systemImage: "sun.max.fill", tint: .orange)
            Text(digest.summary)
                .font(.callout.weight(.semibold))
            ForEach(digest.overdue) { item in
                ItemRow(item: item, overdue: true)
            }
            ForEach(digest.today) { item in
                ItemRow(item: item)
            }
        }
    }
}

#Preview("Box") {
    CaptureView(model: AppModel.shared, close: {})
}
