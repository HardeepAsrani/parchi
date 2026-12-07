import Foundation
import Testing
@testable import ParchiCore

@Suite struct QuestionRulesTests {
    let now = at("2026-12-03T10:00")

    @Test func pendingSkipsAnsweredDoneAndGivenUpItems() {
        let waiting = makeItem(title: "a", needsClarification: true)
        let items = [
            waiting,
            makeItem(title: "clear"),
            makeItem(title: "labelled", needsClarification: true, label: "Raj"),
            makeItem(title: "done", needsClarification: true, state: .done),
            makeItem(title: "ignored twice", needsClarification: true, timesAsked: 2),
        ]
        #expect(QuestionRules.pending(items).map(\.title) == ["a"])
    }

    @Test func asksAboutTheNewestFirst() {
        let older = makeItem(title: "older", createdAt: at("2026-12-01T09:00"), needsClarification: true)
        let newer = makeItem(title: "newer", createdAt: at("2026-12-02T09:00"), needsClarification: true)
        #expect(QuestionRules.forVisit([older, newer], now: now).map(\.title) == ["newer"])
    }

    @Test func asksTwoPerVisitWhenSeveralAreWaiting() {
        let items = (1...3).map { makeItem(title: "q\($0)", createdAt: at("2026-12-0\($0)T09:00"), needsClarification: true) }
        #expect(QuestionRules.forVisit(items, now: now).map(\.title) == ["q3", "q2"])
        #expect(QuestionRules.forVisit(Array(items.prefix(2)), now: now).count == 1)
    }

    @Test func waitsBeforeAskingTheSameItemAgain() {
        let justAsked = makeItem(title: "a", needsClarification: true, timesAsked: 1, lastAskedAt: now.addingTimeInterval(-60))
        let askedYesterday = makeItem(title: "b", needsClarification: true, timesAsked: 1, lastAskedAt: now.addingTimeInterval(-86_400))
        #expect(QuestionRules.forVisit([justAsked], now: now).isEmpty)
        #expect(QuestionRules.forVisit([askedYesterday], now: now).map(\.title) == ["b"])
    }

    @Test func notifiesOnlyAboutZeroContextItems() {
        let bare = makeItem(title: "07700 900123", needsClarification: true, zeroContext: true)
        let partial = makeItem(title: "Sunday thing", needsClarification: true)
        #expect(QuestionRules.forNotification([bare, partial], lastNotificationAt: nil, now: now, timeZone: london).map(\.title) == ["07700 900123"])
    }

    @Test func spacesOutNotifications() {
        let bare = makeItem(title: "x", needsClarification: true, zeroContext: true)
        #expect(QuestionRules.forNotification([bare], lastNotificationAt: now.addingTimeInterval(-3600), now: now, timeZone: london).isEmpty)
        #expect(QuestionRules.forNotification([bare], lastNotificationAt: now.addingTimeInterval(-4 * 3600), now: now, timeZone: london).count == 1)
    }

    @Test func stopsAfterBeingIgnoredTwice() {
        var item = makeItem(title: "x", needsClarification: true, zeroContext: true)
        item = QuestionRules.markAsked(item, now: now)
        #expect(item.timesAsked == 1 && item.lastAskedAt == now)
        let tomorrow = now.addingTimeInterval(86_400)
        #expect(QuestionRules.forVisit([item], now: tomorrow).count == 1)
        item = QuestionRules.markAsked(item, now: tomorrow)
        #expect(QuestionRules.forVisit([item], now: tomorrow.addingTimeInterval(86_400)).isEmpty)
        #expect(QuestionRules.forNotification([item], lastNotificationAt: nil, now: tomorrow.addingTimeInterval(86_400), timeZone: london).isEmpty)
    }

    @Test func writesNotificationText() throws {
        let one = makeItem(title: "07700 900123", needsClarification: true)
        let single = try #require(QuestionRules.notificationText(for: [one]))
        #expect(single.title == "Quick one")
        #expect(single.body == "What is 07700 900123?")

        let many = (1...5).map { makeItem(title: "t\($0)", needsClarification: true) }
        let grouped = try #require(QuestionRules.notificationText(for: many))
        #expect(grouped.title == "5 things need a label")
        #expect(grouped.body == "“t1”, “t2”, “t3” and 2 more. Reply with what they are.")

        #expect(QuestionRules.notificationText(for: []) == nil)
    }

    @Test func waitsUntilAnItemIsAnHourOld() {
        let fresh = makeItem(title: "x", createdAt: now.addingTimeInterval(-30 * 60), needsClarification: true, zeroContext: true)
        let older = makeItem(title: "y", createdAt: now.addingTimeInterval(-61 * 60), needsClarification: true, zeroContext: true)
        #expect(QuestionRules.forNotification([fresh, older], lastNotificationAt: nil, now: now, timeZone: london).map(\.title) == ["y"])
    }

    @Test func notifiesOnlyDuringTheDay() {
        let bare = makeItem(title: "x", needsClarification: true, zeroContext: true)
        #expect(QuestionRules.forNotification([bare], lastNotificationAt: nil, now: at("2026-12-03T08:59"), timeZone: london).isEmpty)
        #expect(QuestionRules.forNotification([bare], lastNotificationAt: nil, now: at("2026-12-03T09:00"), timeZone: london).count == 1)
        #expect(QuestionRules.forNotification([bare], lastNotificationAt: nil, now: at("2026-12-03T20:59"), timeZone: london).count == 1)
        #expect(QuestionRules.forNotification([bare], lastNotificationAt: nil, now: at("2026-12-03T21:00"), timeZone: london).isEmpty)
        // 05:30 in London is 11:00 in Kolkata: the user's own time zone decides.
        let kolkata = TimeZone(identifier: "Asia/Kolkata")!
        #expect(QuestionRules.forNotification([bare], lastNotificationAt: nil, now: at("2026-12-03T05:30"), timeZone: kolkata).count == 1)
    }

    @Test func demoNotificationIgnoresTimingButPrefersZeroContext() {
        let justNow = makeItem(title: "bare", createdAt: now, needsClarification: true, zeroContext: true, lastAskedAt: now)
        let partial = makeItem(title: "partial", needsClarification: true)
        #expect(QuestionRules.forNotificationNow([justNow, partial]).map(\.title) == ["bare"])
        #expect(QuestionRules.forNotificationNow([partial]).map(\.title) == ["partial"])
        #expect(QuestionRules.forNotificationNow([makeItem(title: "clear")]).isEmpty)
    }

    @Test func demoResetMakesAskedQuestionsDueAgain() {
        let ignored = makeItem(title: "ignored", needsClarification: true, timesAsked: 2, lastAskedAt: now)
        let answered = makeItem(title: "answered", needsClarification: true, timesAsked: 1, label: "Raj")
        let fresh = makeItem(title: "fresh", needsClarification: true)
        let reset = QuestionRules.resetAsked([ignored, answered, fresh])
        #expect(reset.map(\.title) == ["ignored"])
        #expect(reset.first?.timesAsked == 0 && reset.first?.lastAskedAt == nil)
        #expect(QuestionRules.forVisit(reset, now: now).map(\.title) == ["ignored"])
    }
}
