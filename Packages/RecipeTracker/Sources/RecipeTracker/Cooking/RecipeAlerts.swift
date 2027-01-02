import Core
import Foundation
import UserNotifications

/// Puts `RecipeAlertPlanner`'s plan in front of the system. The plan is made
/// afresh from the timers and reminders every time either changes, so pausing
/// or stopping a timer takes its notifications away by leaving them out.
@MainActor
enum RecipeAlerts {
    /// The `SelectedModule` raw value a tap opens.
    static let moduleID = "recipes"
    static let timerCategory = "recipes.timer"
    static let nightBeforeCategory = "recipes.nightBefore"

    private static var running: Task<Void, Never>?

    /// The rings the system has been given. Nil before the first plan.
    private static var scheduledRings: Set<Date>?
    /// Some didn't fit in `RecipeAlertPlanner.maximumPending`.
    private static var leftSomeOut = false

    /// Replaces this module's pending notifications with what's wanted now.
    /// Never asks for permission — starting a timer or setting a reminder
    /// does — and does nothing without it.
    ///
    /// One at a time: two overlapping runs could each clear the list before
    /// either had added to it, leaving a stopped timer's ring behind.
    static func reschedule() {
        RecipeTrackerModule.publishPrepCoverage()
        let previous = running
        running = Task { @MainActor in
            await previous?.value
            await perform(asOf: .now)
        }
    }

    private static func perform(asOf now: Date) async {
        let center = UNUserNotificationCenter.current()
        let plan = RecipeAlertPlanner.plan(timers: CookTimers.shared.timers, reminders: NightBeforeStore.shared.reminders, asOf: now)
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter(RecipeAlertPlanner.isOurs)
        center.removePendingNotificationRequests(withIdentifiers: pending)

        // A ring already shown for a timer that has been stopped, or started
        // again, has nothing left to say.
        let live = Set(CookTimers.shared.timers.map { RecipeAlertPlanner.timerPrefix + $0.id.uuidString })
        let delivered = await center.deliveredNotifications().map(\.request.identifier).filter { identifier in
            identifier.hasPrefix(RecipeAlertPlanner.timerPrefix) && !live.contains { identifier.hasPrefix($0) }
        }
        center.removeDeliveredNotifications(withIdentifiers: delivered)

        let rings = plan.compactMap { alert in if case .at(let date) = alert.moment { date } else { nil } }
        scheduledRings = Set(rings)
        leftSomeOut = CookTimers.shared.timers.reduce(0) { $0 + $1.ringDates(after: now).count } > rings.count

        for alert in plan {
            let content = UNMutableNotificationContent()
            content.title = alert.title
            content.subtitle = alert.subtitle
            content.body = alert.body
            content.sound = .default
            content.categoryIdentifier = alert.ringsOnScreen ? timerCategory : nightBeforeCategory
            content.threadIdentifier = alert.destination.recipeURI
            // Read by Core's notification delegate: a tap opens Recipes on the
            // dish, a reminder is never logged as a shared change, and a timer
            // is heard with Recipes on screen.
            content.userInfo = [
                SharedChangeNotifications.moduleUserInfoKey: moduleID,
                SharedChangeNotifications.destinationUserInfoKey: alert.destination.string,
                SharedChangeNotifications.reminderUserInfoKey: true,
                SharedChangeNotifications.ringsOnScreenUserInfoKey: alert.ringsOnScreen,
            ]
            let trigger: UNNotificationTrigger
            switch alert.moment {
            case .at(let date):
                trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(date.timeIntervalSinceNow, 0.1), repeats: false)
            case .on(let components):
                trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            }
            try? await center.add(UNNotificationRequest(identifier: alert.identifier, content: content, trigger: trigger))
        }
    }

    /// Asks once, at the first timer or reminder: the moment it's obvious what
    /// for. Schedules again if the answer was yes, since what was just started
    /// was refused a moment ago.
    static func askForPermission() {
        Task { @MainActor in
            guard await SharedChangeNotifications.isUndetermined() else { return }
            if await SharedChangeNotifications.requestAuthorization() { reschedule() }
        }
    }

    /// A ring has gone, so there's room for one that was left out. Without this
    /// a third ranged timer, with four reminders set, was never heard at all.
    ///
    /// A moment later, and only when there is one: planning takes everything
    /// pending away first, and at the very second of the ring that could be the
    /// ring itself.
    static func refill() {
        guard leftSomeOut else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            reschedule()
        }
    }

    /// Whether the system will make a noise by itself for a ring with the app in
    /// front. Without it, `TimerBell` makes its own.
    static func willBeHeard(_ ring: Date) async -> Bool {
        guard isScheduled(ring, among: scheduledRings) else { return false }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        return hears(status: settings.authorizationStatus, sound: settings.soundSetting)
    }

    static func isScheduled(_ ring: Date, among scheduled: Set<Date>?) -> Bool {
        scheduled?.contains(ring) ?? true
    }

    static func hears(status: UNAuthorizationStatus, sound: UNNotificationSetting) -> Bool {
        switch status {
        case .authorized, .ephemeral: sound == .enabled
        // Provisional notifications are delivered without a sound.
        default: false
        }
    }
}
