import AppIntents
import Foundation

// Spotlight, Siri and Shortcuts actions, built with Apple's App Intents
// framework. macOS lists them automatically: in Spotlight (⌘Space, then type
// "Add to Parchi", or a quick key you assign), in the Shortcuts app, and by
// voice with Siri ("Add to Parchi").

/// "Add to Parchi": capture text without opening Parchi's box.
struct AddToParchiIntent: AppIntent {
    static let title: LocalizedStringResource = "Add to Parchi"
    static let description = IntentDescription("Saves anything to Parchi: a to-do, a reminder, a note or “done milk”. Parchi sorts it out.")
    /// Run in the background: no window opens. (This replaced `openAppWhenRun`
    /// in macOS 26.)
    static let supportedModes: IntentModes = .background

    @Parameter(title: "Text", requestValueDialog: "What should Parchi remember?")
    var text: String

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let reply = await AppModel.shared.capture(text, source: .text)
        return .result(dialog: "\(reply)")
    }
}

/// "Ask Parchi": a question in, the answer out.
struct AskParchiIntent: AppIntent {
    static let title: LocalizedStringResource = "Ask Parchi"
    static let description = IntentDescription("Asks Parchi about something you saved, like “what's the plumber's number?”")
    static let supportedModes: IntentModes = .background

    @Parameter(title: "Question", requestValueDialog: "What do you want to know?")
    var question: String

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let reply = await AppModel.shared.capture(question, source: .text)
        return .result(dialog: "\(reply)")
    }
}

/// Ready-made phrases, so the actions work with Siri and show in Spotlight
/// without any setup. Each phrase must contain the app's name.
struct ParchiShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AddToParchiIntent(),
            phrases: ["Add to \(.applicationName)", "Remember with \(.applicationName)", "Note in \(.applicationName)"],
            shortTitle: "Add to Parchi",
            systemImageName: "note.text.badge.plus"
        )
        AppShortcut(
            intent: AskParchiIntent(),
            phrases: ["Ask \(.applicationName)", "Search \(.applicationName)"],
            shortTitle: "Ask Parchi",
            systemImageName: "questionmark.bubble"
        )
    }
}
