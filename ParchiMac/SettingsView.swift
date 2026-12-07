import AppKit
import ParchiCore
import SwiftUI

// Parchi's Settings: one SwiftUI view per tab. The window and its toolbar
// tabs are made in SettingsWindowController, the standard Mac way.
//
// Each row is a title, at most one short line of detail, and a control on
// the right. In a grouped Form, a second Text in a label is shown as that
// grey detail line.

/// The tabs, in order: name, toolbar icon, and how tall the tab is.
enum SettingsTab: CaseIterable {
    case general, ai, reminders, questions, demo

    var title: String {
        switch self {
        case .general: "General"
        case .ai: "AI"
        case .reminders: "Reminders & Calendar"
        case .questions: "Questions"
        case .demo: "Demo"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .ai: "sparkles"
        case .reminders: "checklist"
        case .questions: "questionmark.bubble"
        case .demo: "play.rectangle"
        }
    }

    var height: CGFloat {
        switch self {
        case .general: 440
        case .ai: 330
        case .reminders: 510
        case .questions: 334
        case .demo: 590
        }
    }

    static let width: CGFloat = 560

    @MainActor @ViewBuilder
    func view(model: AppModel) -> some View {
        switch self {
        case .general: GeneralTab(model: model)
        case .ai: AITab(model: model)
        case .reminders: RemindersTab(model: model)
        case .questions: QuestionsTab(model: model)
        case .demo: DemoTab(model: model)
        }
    }
}

/// Access to another app's data, as a coloured pill: Allowed, Off, Not asked.
private struct AccessPill: View {
    let access: RemindersSync.Access

    var body: some View {
        switch access {
        case .granted: Pill(text: "Allowed", color: .green)
        case .denied: Pill(text: "Off", color: .red)
        case .notAsked: Pill(text: "Not asked", color: .secondary)
        }
    }
}

/// An access row: status pill, plus a button to ask or to open System Settings.
private struct AccessRow: View {
    let title: String
    let detail: String
    let access: RemindersSync.Access
    let request: () -> Void
    let openSettings: () -> Void

    var body: some View {
        LabeledContent {
            HStack(spacing: 8) {
                AccessPill(access: access)
                switch access {
                case .notAsked: Button("Allow…", action: request)
                case .denied: Button("Open Settings…", action: openSettings)
                case .granted: EmptyView()
                }
            }
        } label: {
            Text(title)
            Text(detail)
        }
    }
}

// MARK: - General

/// The app icon, name, version and tagline, at the top of General.
private struct AboutHeader: View {
    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }

    var body: some View {
        HStack(spacing: 14) {
            Image(nsImage: Logo.appIcon)
                .resizable()
                .frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("Parchi").font(.title2.weight(.semibold))
                    Text("Version \(version)").font(.caption).foregroundStyle(.secondary)
                }
                Text("Scribble it. Forget it. Parchi remembers.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.vertical, 4)
    }
}

struct GeneralTab: View {
    let model: AppModel
    @State private var confirmingClear = false
    @State private var clearing = false
    @State private var clearResult: String?

    var body: some View {
        Form {
            Section {
                AboutHeader()
            }
            Section {
                LabeledContent("Keyboard shortcut", value: "⌃⌥Space")
                Toggle(isOn: Binding(get: { model.openAtLogin }, set: { model.openAtLogin = $0 })) {
                    Text("Open at login")
                    Text("Start Parchi in the menu bar when you log in.")
                }
            }

            Section("Morning digest") {
                Toggle(isOn: Binding(get: { model.digestEnabled }, set: { model.digestEnabled = $0 })) {
                    Text("Send a morning summary")
                    Text("“3 things today, 1 overdue.” Skipped when there's nothing to say.")
                }
                DatePicker("Time", selection: digestTime, displayedComponents: .hourAndMinute)
                    .disabled(!model.digestEnabled)
            }

            Section {
                LabeledContent {
                    HStack(spacing: 8) {
                        if clearing { ProgressView().controlSize(.small) }
                        Button("Clear…", role: .destructive) { confirmingClear = true }
                            .disabled(clearing)
                    }
                } label: {
                    Text("Clear everything")
                    Text(clearResult ?? "Removes Parchi's items, photos, reminders and events. Keeps your key and settings.")
                }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        // A standard macOS confirmation: this can't be undone.
        .confirmationDialog("Clear everything in Parchi?", isPresented: $confirmingClear) {
            Button("Clear Everything", role: .destructive) {
                clearing = true
                clearResult = nil
                Task {
                    clearResult = await model.clearEverything()
                    clearing = false
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Every item, capture and saved photo is deleted, with the reminders and events Parchi created (and its lists and calendar, if that leaves them empty). Anything you added to them yourself stays. Your API key and settings stay. This can't be undone.")
        }
    }

    /// The digest time as a Date for the DatePicker, stored as minutes.
    private var digestTime: Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(bySettingHour: model.digestMinutes / 60, minute: model.digestMinutes % 60, second: 0, of: .now) ?? .now
            },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                model.digestMinutes = (parts.hour ?? 8) * 60 + (parts.minute ?? 0)
            }
        )
    }
}

// MARK: - AI

struct AITab: View {
    let model: AppModel
    @State private var keyDraft = ""

    var body: some View {
        Form {
            Section("OpenAI") {
                LabeledContent {
                    HStack(spacing: 8) {
                        SecureField("", text: $keyDraft, prompt: Text(model.hasAPIKey ? "Paste to replace" : "sk-…"))
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 200)
                        Button("Save") {
                            model.saveAPIKey(keyDraft)
                            keyDraft = ""
                        }
                        .disabled(keyDraft.isEmpty)
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text("API key")
                        if model.hasAPIKey { Pill(text: "Saved", color: .green) }
                    }
                    Text("Kept in your Mac's Keychain.")
                }

                Picker(selection: Binding(get: { model.model }, set: { model.model = $0 })) {
                    ForEach(AppModel.models, id: \.self) { Text($0) }
                } label: {
                    Text("Model")
                    Text("Luna is fastest and cheapest; Sol and Astra understand best.")
                }
            }

            Section("Offline") {
                LabeledContent {
                    if let reason = model.onDeviceStatus {
                        Pill(text: "Not ready", color: .orange).help(reason)
                    } else {
                        Pill(text: "Ready", color: .green)
                    }
                } label: {
                    Text("Apple's on-device model")
                    Text(model.onDeviceStatus ?? "Sorts captures on this Mac when OpenAI isn't available.")
                }
            }

            Section {
                Label("Your items stay on this Mac. Only what you capture is sent to OpenAI, with storage turned off.", systemImage: "lock")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
    }
}

// MARK: - Reminders & Calendar

struct RemindersTab: View {
    let model: AppModel

    var body: some View {
        Form {
            Section("Apple Reminders") {
                AccessRow(
                    title: "Access", detail: "Lists: \(RemindersSync.listName), \(RemindersSync.shoppingListName)",
                    access: model.remindersAccess, request: model.requestRemindersAccess,
                    openSettings: model.openRemindersPrivacySettings
                )
                Toggle(isOn: policy(\.scheduledItems)) {
                    Text("Items with a date")
                    Text("Alerts on your Mac, iPhone and Watch.")
                }
                Toggle(isOn: policy(\.shopping)) {
                    Text("Shopping")
                    Text("In its own “\(RemindersSync.shoppingListName)” list.")
                }
                Toggle("Tasks without a date", isOn: policy(\.undatedTasks))
                Toggle("Books and shows to read or watch", isOn: policy(\.readLater))
            }

            Section("Apple Calendar") {
                AccessRow(
                    title: "Access", detail: "Calendar: \(CalendarSync.calendarName)",
                    access: model.calendarAccess, request: model.requestCalendarAccess,
                    openSettings: model.openCalendarPrivacySettings
                )
                Toggle(isOn: policy(\.eventsToCalendar)) {
                    Text("Put events in Calendar")
                    Text("“Movie on the 3rd at 5pm” becomes an event, not a reminder.")
                }
            }

            Section {
                Text("Notes, contacts and ideas stay in Parchi unless they have a date. Changes apply to new captures.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
    }

    /// A binding to one switch of the policy, for a Toggle.
    private func policy(_ keyPath: WritableKeyPath<ReminderPolicy, Bool>) -> Binding<Bool> {
        Binding(get: { model.reminderPolicy[keyPath: keyPath] }, set: { model.reminderPolicy[keyPath: keyPath] = $0 })
    }
}

// MARK: - Questions

struct QuestionsTab: View {
    let model: AppModel

    var body: some View {
        Form {
            Section {
                AccessRow(
                    title: "Notifications", detail: "For questions and the morning digest.",
                    access: notificationAccess, request: model.requestNotificationPermission,
                    openSettings: model.openNotificationSettings
                )
            }

            Section {
                LabeledContent("In the box", value: "1 per visit, 2 if several wait")
                LabeledContent("By notification", value: "Grouped, every 3 hours at most")
                LabeledContent("Quiet hours", value: "None before 9:00 or after 21:00")
                LabeledContent("Ignored twice", value: "Keeps its best guess, stops asking")
            } header: {
                Text("How often Parchi asks")
            } footer: {
                Text("Parchi asks about things it couldn't understand, like a number pasted on its own, so it can answer questions about them later.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .onAppear(perform: model.refreshNotificationPermission)
    }

    private var notificationAccess: RemindersSync.Access {
        switch model.notificationPermission {
        case .notAsked: .notAsked
        case .allowed: .granted
        case .denied: .denied
        }
    }
}

// MARK: - Demo

/// One demo trigger as a compact tile: icon, name, one short line. Click to
/// run; the full explanation shows on hover.
private struct DemoTile: View {
    let symbol: String
    let tint: Color
    let title: String
    let detail: String
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 28, height: 28)
                    .background(tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.callout.weight(.medium))
                        .lineLimit(1)
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                Color.primary.opacity(hovering ? 0.09 : 0.045),
                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
    }
}

/// A demo mode as a tile: click to turn it on or off. Tinted when on.
private struct DemoToggleTile: View {
    let symbol: String
    let tint: Color
    let title: String
    let help: String
    @Binding var isOn: Bool
    @State private var hovering = false

    var body: some View {
        Button { isOn.toggle() } label: {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isOn ? .white : tint)
                    .frame(width: 28, height: 28)
                    .background(isOn ? tint : tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                Text(title)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                Spacer(minLength: 0)
                Pill(text: isOn ? "On" : "Off", color: isOn ? tint : .secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isOn ? tint.opacity(0.12) : Color.primary.opacity(hovering ? 0.09 : 0.045),
                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
        .animation(.easeOut(duration: 0.15), value: isOn)
    }
}

/// Buttons to show each feature on demand, without waiting for the right
/// moment. Every feature gets a trigger here as it's built.
struct DemoTab: View {
    let model: AppModel

    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            section("Modes") {
                DemoToggleTile(symbol: "rectangle.stack.fill", tint: .teal, title: "Sample content",
                               help: "Shows every part of the box with made-up items. Nothing is saved.",
                               isOn: Binding(get: { model.showSampleContent }, set: { model.showSampleContent = $0 }))
                DemoToggleTile(symbol: "laptopcomputer", tint: .indigo, title: "On-device model",
                               help: model.onDeviceStatus ?? "Sorts captures with Apple's on-device model instead of OpenAI.",
                               isOn: Binding(get: { model.preferOnDevice }, set: { model.preferOnDevice = $0 }))
            }

            section("Capture") {
                DemoTile(symbol: "mic.fill", tint: .red, title: "Voice", detail: "Mic on, ready to speak",
                         help: "Opens the box with the mic on. Speak, then press Return.", action: model.demoStartVoice)
                DemoTile(symbol: "doc.text.image", tint: .orange, title: "Parking ticket", detail: "A photo becomes a reminder",
                         help: "Drops a photo of a parking ticket on the box. Parchi adds “pay the ticket” with the deadline.", action: model.demoAddParkingTicket)
                DemoTile(symbol: "calendar", tint: .red, title: "Calendar event", detail: "Movie on Saturday at 5pm",
                         help: "Types “Movie on Saturday at 5pm at the Odeon”. It goes to the Parchi calendar.", action: model.demoAddEvent)
                DemoTile(symbol: "magnifyingglass", tint: .blue, title: "Spotlight action", detail: "Add to Parchi: Buy beer",
                         help: "Runs the “Add to Parchi” action, as ⌘Space would.", action: model.demoRunAddToParchi)
            }

            section("Ask later") {
                DemoTile(symbol: "bell.badge.fill", tint: .orange, title: "Question notification", detail: "Sends it now",
                         help: "Sends the “whose number is this?” notification now, skipping the wait. Reply “Raj, plumber”.", action: model.demoSendQuestionNotification)
                DemoTile(symbol: "arrow.counterclockwise", tint: .blue, title: "Ask again", detail: "Brings questions back",
                         help: "Makes questions already asked or ignored come back the next time the box opens.", action: model.demoMakeQuestionsDue)
            }

            section("Drafts and look-ups") {
                DemoTile(symbol: "gift.fill", tint: .pink, title: "Birthday party", detail: "Loads the invite example",
                         help: "Saves Maya's 30th and Brian's number. Then type “remind me to invite Brian to the birthday party”.", action: model.demoLoadPartyExample)
                DemoTile(symbol: "book.fill", tint: .purple, title: "Book cover", detail: "Link and price from a photo",
                         help: "Drops a book cover with “buy this from Amazon”. Parchi finds the book, a link and a price.", action: model.demoAddBookCover)
            }

            section("Daily and cleanup") {
                DemoTile(symbol: "sun.max.fill", tint: .yellow, title: "Morning digest", detail: "Sends today's summary",
                         help: "Sends the morning digest now. Click the notification to open it in the box.", action: model.demoSendDigest)
                DemoTile(symbol: "text.bubble.fill", tint: .teal, title: "Ask Parchi", detail: "What's the plumber's number?",
                         help: "Asks “what's the plumber's number?” in the box. Answer the question notification first.", action: model.demoAsk)
                DemoTile(symbol: "hourglass", tint: .gray, title: "Stale item", detail: "“Still want this?” check",
                         help: "Makes an item look untouched for 20 days, so the box asks whether you still want it.", action: model.demoMakeStale)
                DemoTile(symbol: "archivebox.fill", tint: .brown, title: "Archive ignored", detail: "Skips the week's wait",
                         help: "Archives items whose “still want this?” check was ignored, without waiting a week.", action: model.demoArchiveIgnored)
            }

            Spacer(minLength: 0)

            // What the last tile did. Always one line, so it never moves
            // anything; the full text shows on hover.
            Label(model.demoMessage ?? "Click a tile to run it. Hover for details.", systemImage: "info.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .help(model.demoMessage ?? "")
        }
        .padding(20)
        // Pin to the top, so nothing can slide under the toolbar.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder tiles: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: title)
            LazyVGrid(columns: columns, spacing: 10, content: tiles)
        }
    }
}
