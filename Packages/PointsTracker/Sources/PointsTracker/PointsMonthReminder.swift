import Core
import Foundation
import UserNotifications

/// "Time to update your points balances" on the 1st of every month, at 10 in
/// the morning: an hour after Finance's own reminder, so the two don't land
/// together.
///
/// One notification that repeats, where Finance schedules a year of them. iOS
/// keeps 64 pending for the whole app and silently drops the rest, and Finance,
/// TV and Recipes may already hold 60 between them. It can't name its month,
/// which is the price. Local, so each partner gets their own and nothing syncs.
public enum PointsMonthReminder {
    /// Settings' "Monthly reminder" switch. On by default.
    public static let enabledKey = "points.monthlyReminder"
    /// A reschedule clears only identifiers starting with this.
    static let identifierPrefix = "points.monthStart."

    struct Reminder: Equatable, Sendable {
        var identifier: String
        var title: String
        var body: String
        var day: Int?
        var hour: Int?
        var repeats: Bool
    }

    static let monthly = Reminder(
        identifier: identifierPrefix + "monthly",
        title: "A new month has started",
        body: "Time to update your points balances.",
        day: 1,
        hour: 10,
        repeats: true
    )

    public static func isEnabled(defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: enabledKey) as? Bool ?? true
    }

    /// What has to change for the right reminder, and only that, to be
    /// pending. One that's already there as it should be is left alone.
    static func plan(pending: [Reminder], isEnabled: Bool) -> (remove: [String], add: Reminder?) {
        let ours = pending.filter { $0.identifier.hasPrefix(identifierPrefix) }
        let isPending = isEnabled && ours.contains(monthly)
        let remove = ours.filter { !isEnabled || $0 != monthly }.map(\.identifier)
        return (remove, isEnabled && !isPending ? monthly : nil)
    }

    /// Makes sure the reminder is pending, or removes it when the switch is
    /// off. Asks for permission the first time; without it the center drops it
    /// silently. `now` makes no difference to a trigger that repeats; it's here
    /// so every tracker's reminder is called the same way.
    public static func reschedule(asOf now: Date = .now) async {
        let center = UNUserNotificationCenter.current()
        let isEnabled = isEnabled()
        if isEnabled, await center.notificationSettings().authorizationStatus == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
        }
        let plan = plan(pending: await center.pendingNotificationRequests().map(Reminder.init), isEnabled: isEnabled)
        if !plan.remove.isEmpty { center.removePendingNotificationRequests(withIdentifiers: plan.remove) }
        if let reminder = plan.add { try? await center.add(reminder.request) }
    }
}

extension PointsMonthReminder.Reminder {
    init(_ request: UNNotificationRequest) {
        let trigger = request.trigger as? UNCalendarNotificationTrigger
        self.init(
            identifier: request.identifier,
            title: request.content.title,
            body: request.content.body,
            day: trigger?.dateComponents.day,
            hour: trigger?.dateComponents.hour,
            repeats: trigger?.repeats ?? false
        )
    }

    var request: UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.threadIdentifier = "points.monthStart"
        // Read by Core's notification delegate: a tap opens Points, and it's
        // a reminder, not a partner's change.
        content.userInfo = ["module": "points", SharedChangeNotifications.reminderUserInfoKey: true]
        let trigger = UNCalendarNotificationTrigger(dateMatching: DateComponents(day: day, hour: hour), repeats: repeats)
        return UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
    }
}
