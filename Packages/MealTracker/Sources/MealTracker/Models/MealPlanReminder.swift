import Core
import Foundation
import UserNotifications

/// "Plan next week's meals" every Saturday at 10 in the morning.
///
/// One repeating trigger, and not a run of dated ones as Finance's
/// `FinanceMonthReminder` has: iOS keeps 64 pending notifications for the
/// whole app and drops the furthest without a word, and Finance, TV, Recipes
/// and the prep steps (`MealPrepReminders`) can hold 61 of them. It's local, so each person in a shared plan
/// gets their own and nothing syncs.
public enum MealPlanReminder {
    /// Settings' "Weekly meal plan reminder" switch. On by default.
    public static let enabledKey = "meals.weeklyReminder"
    /// A reschedule clears exactly the requests whose identifier starts with
    /// this, and nothing else.
    static let identifierPrefix = "meals.planWeek."
    static let identifier = identifierPrefix + "weekly"
    /// Saturday, as `Calendar` counts: 1 is Sunday, whatever day the reader's
    /// week starts on.
    static let weekday = 7
    static let hour = 10

    public static func isEnabled(defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: enabledKey) as? Bool ?? true
    }

    static func makeRequest() -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = "Plan next week's meals"
        content.body = "A few minutes now, and the meals are settled from Sunday to Saturday."
        content.sound = .default
        content.threadIdentifier = "meals.planWeek"
        // Read by Core's notification delegate: a tap opens Meals.
        content.userInfo = [
            SharedChangeNotifications.moduleUserInfoKey: "meals",
            SharedChangeNotifications.reminderUserInfoKey: true,
        ]
        let trigger = UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: hour, weekday: weekday), repeats: true)
        return UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
    }

    struct Plan: Equatable {
        var removing: [String] = []
        var adds = false
    }

    /// What has to change for `pending` to be right. Nothing, when it already
    /// is: this runs every time Meals opens.
    static func plan(pending: [UNNotificationRequest], isEnabled: Bool) -> Plan {
        let own = pending.filter { $0.identifier.hasPrefix(identifierPrefix) }
        let wanted = makeRequest()
        let isThere = isEnabled && own.contains { isSame($0, wanted) }
        return Plan(
            removing: own.filter { !(isThere && $0.identifier == identifier) }.map(\.identifier),
            adds: isEnabled && !isThere
        )
    }

    private static func isSame(_ lhs: UNNotificationRequest, _ rhs: UNNotificationRequest) -> Bool {
        guard let left = lhs.trigger as? UNCalendarNotificationTrigger, let right = rhs.trigger as? UNCalendarNotificationTrigger else { return false }
        return lhs.identifier == rhs.identifier
            && left.repeats == right.repeats
            && left.dateComponents.weekday == right.dateComponents.weekday
            && left.dateComponents.hour == right.dateComponents.hour
            && lhs.content.title == rhs.content.title
            && lhs.content.body == rhs.content.body
            && NSDictionary(dictionary: lhs.content.userInfo).isEqual(to: rhs.content.userInfo)
    }

    /// Makes sure the one reminder is pending, or gone when the switch is off.
    /// Asks for permission the first time; without it the center drops it
    /// silently.
    ///
    /// `now` changes nothing, since the trigger names no date. It's there so
    /// every tracker's reminder is called the same way.
    public static func reschedule(asOf now: Date = .now) async {
        let center = UNUserNotificationCenter.current()
        let plan = plan(pending: await center.pendingNotificationRequests(), isEnabled: isEnabled())
        if !plan.removing.isEmpty { center.removePendingNotificationRequests(withIdentifiers: plan.removing) }
        guard plan.adds else { return }
        if await center.notificationSettings().authorizationStatus == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
        }
        try? await center.add(makeRequest())
    }
}
