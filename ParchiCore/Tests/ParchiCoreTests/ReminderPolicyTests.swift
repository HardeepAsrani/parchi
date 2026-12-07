import Foundation
import Testing
@testable import ParchiCore

@Suite struct ReminderPolicyTests {
    let dated = makeItem(title: "Dentist", type: .reminder, due: "2026-12-08T15:00")
    let datedNote = makeItem(title: "Passport expires", type: .note, due: "2027-03-01")
    let undatedTask = makeItem(title: "Fix the shelf", type: .task)
    let milk = makeItem(title: "Milk", type: .shopping)
    let datedShopping = makeItem(title: "Cake", type: .shopping, due: "2026-12-05")
    let book = makeItem(title: "Project Hail Mary", type: .readLater)
    let contact = makeItem(title: "Raj (plumber)", type: .contact)
    let idea = makeItem(title: "App idea", type: .idea)

    @Test func defaultsToDatedItemsOnly() {
        let policy = ReminderPolicy()
        #expect(policy.list(for: dated) == .main)
        #expect(policy.list(for: datedNote) == .main)
        #expect(policy.list(for: datedShopping) == .main)
        for item in [undatedTask, milk, book, contact, idea] {
            #expect(policy.list(for: item) == nil, "\(item.title)")
        }
    }

    @Test func sendsAllShoppingToTheShoppingList() {
        let policy = ReminderPolicy(shopping: true)
        #expect(policy.list(for: milk) == .shopping)
        #expect(policy.list(for: datedShopping) == .shopping)
        #expect(policy.list(for: dated) == .main)
    }

    @Test func canKeepDatedItemsOut() {
        let policy = ReminderPolicy(scheduledItems: false, undatedTasks: true)
        #expect(policy.list(for: dated) == nil)
        #expect(policy.list(for: undatedTask) == .main)
    }

    @Test func sendsUndatedTasksAndReadLaterWhenOn() {
        let policy = ReminderPolicy(undatedTasks: true, readLater: true)
        #expect(policy.list(for: undatedTask) == .main)
        #expect(policy.list(for: book) == .main)
        #expect(policy.list(for: contact) == nil)
        #expect(policy.list(for: idea) == nil)
        #expect(policy.list(for: milk) == nil)
    }
}
