import Core
import CoreData
import Foundation
import ObjectiveC
import Testing
import UserNotifications
@testable import PointsTracker

private nonisolated(unsafe) var associatedContainerKey: UInt8 = 0

@MainActor
private func makeHousehold() -> SharedPointsHousehold {
    let container = CloudSharedStore.makeContainer(
        name: "PointsMonthTests-\(UUID().uuidString)",
        model: PointsModel.make(),
        containerID: "iCloud.com.bhavikjain.trackers.tests",
        inMemory: true
    )
    let context = container.viewContext
    objc_setAssociatedObject(context, &associatedContainerKey, container, .OBJC_ASSOCIATION_RETAIN)
    return HouseholdResolver.forWriting(in: context, container: container)
}

private func day(_ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
    Calendar.current.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
}

// MARK: - The reminder

@Test func theReminderIsOneThatRepeatsOnTheFirst() throws {
    let request = PointsMonthReminder.monthly.request
    #expect(request.identifier == "points.monthStart.monthly")
    let trigger = try #require(request.trigger as? UNCalendarNotificationTrigger)
    #expect(trigger.repeats, "A year of separate ones wouldn't fit beside the other trackers' reminders")
    #expect(trigger.dateComponents.day == 1)
    #expect(trigger.dateComponents.hour == 10)
    #expect(trigger.dateComponents.month == nil)
    #expect(request.content.body == "Time to update your points balances.")
    #expect(request.content.userInfo["module"] as? String == "points")
    #expect(request.content.userInfo[SharedChangeNotifications.reminderUserInfoKey] as? Bool == true)
}

@Test func aReminderAlreadyPendingIsLeftAlone() {
    let pending = PointsMonthReminder.Reminder(PointsMonthReminder.monthly.request)
    let plan = PointsMonthReminder.plan(pending: [pending], isEnabled: true)
    #expect(plan.remove.isEmpty)
    #expect(plan.add == nil)
}

@Test func onlyPointsOwnRemindersAreEverCleared() {
    var finance = PointsMonthReminder.monthly
    finance.identifier = "finance.monthStart.2026-11"
    var old = PointsMonthReminder.monthly
    old.hour = 8
    var stray = PointsMonthReminder.monthly
    stray.identifier = "points.monthStart.2026-11"

    let on = PointsMonthReminder.plan(pending: [finance, old, stray], isEnabled: true)
    #expect(on.remove == ["points.monthStart.monthly", "points.monthStart.2026-11"])
    #expect(on.add == PointsMonthReminder.monthly)

    let off = PointsMonthReminder.plan(pending: [finance, PointsMonthReminder.monthly], isEnabled: false)
    #expect(off.remove == ["points.monthStart.monthly"])
    #expect(off.add == nil)
}

@Test func theReminderIsOnUntilSwitchedOff() throws {
    let name = "PointsMonthTests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    #expect(PointsMonthReminder.enabledKey == "points.monthlyReminder")
    #expect(PointsMonthReminder.isEnabled(defaults: defaults))
    defaults.set(false, forKey: PointsMonthReminder.enabledKey)
    #expect(!PointsMonthReminder.isEnabled(defaults: defaults))
}

// MARK: - Not updated this month

@Test func aBalanceIsDueOnceTheMonthTurns() {
    #expect(PointsMonthCheck.isDue(day(10, 31, 23), asOf: day(11, 1, 0)))
    #expect(!PointsMonthCheck.isDue(day(11, 1, 0), asOf: day(11, 30)))
}

@MainActor
@Test func confirmingABalanceTakesItOffTheList() throws {
    let household = makeHousehold()
    let context = try #require(household.managedObjectContext)
    let hotel = SharedPointsAccount(name: "Hotel card", kind: .hotel, household: household)
    hotel.recordBalance(10_000, asOf: day(9, 3))
    let airline = SharedPointsAccount(name: "Airline", kind: .airline, household: household)
    airline.recordBalance(500, asOf: day(8, 3))
    let card = SharedPointsAccount(name: "Card", kind: .creditCard, household: household)
    card.recordBalance(900, asOf: day(11, 1))
    try context.save()
    let all = [hotel, airline, card]

    #expect(PointsMonthCheck.due(all, asOf: day(11, 2)).map(\.name) == ["Airline", "Hotel card"], "Longest unchecked first")

    hotel.confirmBalance(asOf: day(11, 2))
    #expect(hotel.balance == 10_000)
    #expect(hotel.entries?.count == 1, "Nothing happened to the balance, so nothing goes in its history")
    #expect(PointsMonthCheck.due(all, asOf: day(11, 2)).map(\.name) == ["Airline"])

    context.delete(airline)
    #expect(PointsMonthCheck.due(all, asOf: day(11, 2)).isEmpty, "A deleted one is never read")
}
