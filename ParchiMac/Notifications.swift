import Foundation
import ParchiCore
import UserNotifications

/// Sends Parchi's notifications and handles what the user does with them.
///
/// Uses Apple's UserNotifications framework. A notification "category" lists
/// the buttons a notification has; ours for a single question has a text
/// field (`UNTextInputNotificationAction`), so the user can answer
/// "Raj, plumber" right in the notification without opening Parchi.
final class Notifications: NSObject, UNUserNotificationCenterDelegate {
    enum Permission: Equatable {
        case notAsked
        case allowed
        case denied
    }

    nonisolated private static let questionCategory = "PARCHI_QUESTION"
    nonisolated private static let questionsCategory = "PARCHI_QUESTIONS"
    nonisolated private static let answerAction = "ANSWER"
    nonisolated private static let itemIdsKey = "itemIds"
    nonisolated private static let digestCategory = "PARCHI_DIGEST"

    /// Called with an item id and the typed reply.
    var onAnswer: ((UUID, String) -> Void)?
    /// Called when the user clicks a notification, to open the box. `true`
    /// when it was the morning digest, so the box shows the digest card.
    var onOpen: ((_ isDigest: Bool) -> Void)?

    private let center = UNUserNotificationCenter.current()

    override init() {
        super.init()
        center.delegate = self
        let answer = UNTextInputNotificationAction(
            identifier: Self.answerAction, title: "Answer", options: [],
            textInputButtonTitle: "Save", textInputPlaceholder: "e.g. Raj, plumber"
        )
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Self.questionCategory, actions: [answer], intentIdentifiers: []),
            // A group of questions opens the box instead: one reply can't
            // label several things.
            UNNotificationCategory(identifier: Self.questionsCategory, actions: [], intentIdentifiers: []),
            UNNotificationCategory(identifier: Self.digestCategory, actions: [], intentIdentifiers: []),
        ])
    }

    func permission() async -> Permission {
        switch await center.notificationSettings().authorizationStatus {
        case .notDetermined: .notAsked
        case .denied: .denied
        default: .allowed
        }
    }

    /// Shows macOS's permission prompt the first time.
    func requestPermission() async -> Bool {
        if await permission() == .notAsked {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
        }
        return await permission() == .allowed
    }

    /// One notification for these items: a reply field for one item, or
    /// "N things need a label" for several.
    func sendQuestions(_ items: [Item]) async throws {
        guard let text = QuestionRules.notificationText(for: items) else { return }
        let content = UNMutableNotificationContent()
        content.title = text.title
        content.body = text.body
        content.sound = .default
        content.categoryIdentifier = items.count == 1 ? Self.questionCategory : Self.questionsCategory
        content.userInfo = [Self.itemIdsKey: items.map(\.id.uuidString)]
        // A fixed identifier replaces an older question notification still on
        // screen, instead of piling up.
        let request = UNNotificationRequest(identifier: "parchi-questions", content: content, trigger: nil)
        try await center.add(request)
    }

    /// The morning digest: "3 things today, 1 overdue, 1 quick question."
    func sendDigest(_ digest: Digest) async throws {
        let text = DigestSchedule.notificationText(for: digest)
        let content = UNMutableNotificationContent()
        content.title = text.title
        content.body = text.body
        content.sound = .default
        content.categoryIdentifier = Self.digestCategory
        let request = UNNotificationRequest(identifier: "parchi-digest", content: content, trigger: nil)
        try await center.add(request)
    }

    /// Removes Parchi's notifications, shown and scheduled.
    func removeAll() {
        center.removeAllDeliveredNotifications()
        center.removeAllPendingNotificationRequests()
    }

    // MARK: - UNUserNotificationCenterDelegate

    // macOS calls these on a background thread, so they're `nonisolated`
    // (not tied to the main thread), copy out the plain values they need,
    // and hop to the main thread to act on them.

    /// Show notifications even while Parchi counts as the active app.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        let ids = (response.notification.request.content.userInfo[Self.itemIdsKey] as? [String] ?? [])
            .compactMap(UUID.init(uuidString:))
        let reply = (response as? UNTextInputNotificationResponse)?.userText
        let action = response.actionIdentifier
        let isDigest = response.notification.request.content.categoryIdentifier == Self.digestCategory
        await MainActor.run {
            if action == Self.answerAction, let reply, let id = ids.first {
                onAnswer?(id, reply)
            } else if action == UNNotificationDefaultActionIdentifier {
                onOpen?(isDigest)
            }
        }
    }
}
