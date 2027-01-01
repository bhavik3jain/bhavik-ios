import Core
import Foundation
import Testing
import UserNotifications
@testable import MealTracker

@Test func theReminderIsOneRepeatingSaturdayMorning() throws {
    let request = MealPlanReminder.makeRequest()
    let trigger = try #require(request.trigger as? UNCalendarNotificationTrigger)
    #expect(request.identifier == "meals.planWeek.weekly")
    #expect(trigger.repeats)
    #expect(trigger.dateComponents == DateComponents(hour: 10, weekday: 7))
    #expect(request.content.title == "Plan next week's meals")
    #expect(request.content.userInfo["module"] as? String == "meals")
    #expect(request.content.userInfo[SharedChangeNotifications.reminderUserInfoKey] as? Bool == true)

    // Saturday 26 December 2026, wherever the reader's week starts.
    for firstWeekday in [1, 2, 7] {
        let calendar = calendar(firstWeekday: firstWeekday)
        let next = try #require(calendar.nextDate(after: noon("2026-12-21"), matching: trigger.dateComponents, matchingPolicy: .nextTime))
        #expect(MealDay(next, in: calendar) == day("2026-12-26"))
        #expect(calendar.component(.hour, from: next) == 10)
    }
}

private func pending(_ identifier: String, title: String = "Old") -> UNNotificationRequest {
    let content = UNMutableNotificationContent()
    content.title = title
    return UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
}

@Test func theReminderIsAddedOnceAndTouchesNobodyElses() {
    let others = [pending("finance.monthStart.2027-01"), pending("meals.other")]
    let current = MealPlanReminder.makeRequest()
    #expect(MealPlanReminder.plan(pending: others, isEnabled: true) == .init(removing: [], adds: true))
    #expect(MealPlanReminder.plan(pending: others + [current], isEnabled: true) == .init())
    #expect(MealPlanReminder.plan(pending: others + [current], isEnabled: false) == .init(removing: [current.identifier]))
    #expect(MealPlanReminder.plan(pending: [pending("meals.planWeek.weekly")], isEnabled: true) == .init(removing: ["meals.planWeek.weekly"], adds: true), "Its wording changed")
    #expect(MealPlanReminder.plan(pending: [current, pending("meals.planWeek.2027")], isEnabled: true) == .init(removing: ["meals.planWeek.2027"]))
}

@Test func theReminderIsOnUntilTurnedOff() throws {
    let name = "MealReminderTests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    #expect(MealPlanReminder.enabledKey == "meals.weeklyReminder")
    #expect(MealPlanReminder.isEnabled(defaults: defaults))
    defaults.set(false, forKey: MealPlanReminder.enabledKey)
    #expect(!MealPlanReminder.isEnabled(defaults: defaults))
}
