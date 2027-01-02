import Core
import CoreData
import Foundation
import UserNotifications

/// "Soak the beans for Tuesday’s dinner", as a local notification planned on
/// this device from the plan everybody shares (`MealPrepPlanner`).
///
/// Planned afresh at launch, on leaving the app, and a moment after anything
/// in Meals' store changes, here or from a partner: a meal that's moved or
/// taken off takes its reminders with it. The app calls `start` and, on
/// leaving, `reschedule`.
@MainActor
public enum MealPrepReminders {
    /// Settings' "Meal prep reminders" switch, for this device only. On by
    /// default.
    public nonisolated static let enabledKey = "meals.prepReminders"
    nonisolated static let categoryIdentifier = "meals.prep"

    public nonisolated static func isEnabled(defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: enabledKey) as? Bool ?? true
    }

    private static var container: NSPersistentCloudKitContainer?
    private static var observers: [any NSObjectProtocol] = []
    private static var running: Task<Void, Never>?
    private static var pending: Task<Void, Never>?

    /// Watches the store from here on, and plans from what's in it now. Again
    /// with the same one does nothing.
    public static func start(container: NSPersistentCloudKitContainer) {
        guard self.container !== container else { return }
        self.container = container
        observers.forEach(NotificationCenter.default.removeObserver)
        // A partner's change reaches the context as well as the store, in
        // either order, and only one of them for a meal not on screen.
        let sources: [(Notification.Name, AnyObject?)] = [
            (.NSManagedObjectContextDidSave, container.viewContext),
            (.NSManagedObjectContextObjectsDidChange, container.viewContext),
            (.NSPersistentStoreRemoteChange, container.persistentStoreCoordinator),
            (PrepCoverage.didChange, nil),
            (.NSSystemTimeZoneDidChange, nil),
        ]
        observers = sources.map { name, object in
            NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { _ in
                MainActor.assumeIsolated { changed() }
            }
        }
        changed()
    }

    /// Something a reminder goes by has changed. Planned a second later, once
    /// for everything that happens in that second. Not put off by what comes
    /// after: a long import would never have let it run.
    static func changed() {
        guard pending == nil, container != nil else { return }
        pending = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            pending = nil
            await reschedule()
        }
    }

    /// Makes what's pending match the plan. Never asks for permission, and
    /// schedules nothing without it.
    ///
    /// One at a time: two overlapping runs could each take away what the
    /// other had just added.
    public static func reschedule(asOf now: Date = .now) async {
        let previous = running
        let task = Task { @MainActor in
            await previous?.value
            await perform(asOf: now)
        }
        running = task
        await task.value
    }

    private static func perform(asOf now: Date) async {
        guard let container else { return }
        let center = UNUserNotificationCenter.current()
        let canPost = isEnabled() ? await SharedChangeNotifications.isAuthorized() : false
        // Read after the waits, so the plan is of what's there now.
        let own = await center.pendingNotificationRequests().filter { $0.identifier.hasPrefix(MealPrepPlanner.Alert.identifierPrefix) }
        let tasks = tasks(in: container.viewContext, container: container, asOf: now)
        let alerts = MealPrepPlanner.alerts(tasks, ticked: MealPrepTicks.shared.ticked, asOf: now)
        let change = plan(pending: own, wanted: canPost ? alerts.map { request(for: $0) } : [])
        if !change.removing.isEmpty { center.removePendingNotificationRequests(withIdentifiers: change.removing) }
        for request in change.adding { try? await center.add(request) }

        // One already shown, for a step since done or a meal since taken off,
        // has nothing left to say.
        let ticked = MealPrepTicks.shared.ticked
        let live = Set(tasks.filter { !$0.isTicked(in: ticked) }.map(MealPrepPlanner.identifier))
        let delivered = await center.deliveredNotifications().map(\.request.identifier)
            .filter { $0.hasPrefix(MealPrepPlanner.Alert.identifierPrefix) && !live.contains($0) }
        if !delivered.isEmpty { center.removeDeliveredNotifications(withIdentifiers: delivered) }
    }

    /// The household's, as the Week screen shows it.
    static func tasks(
        in context: NSManagedObjectContext,
        container: NSPersistentCloudKitContainer?,
        covers: [PrepCover] = PrepCoverage.covers(),
        asOf now: Date = .now,
        calendar: Calendar = .current
    ) -> [MealPrepTask] {
        let household = MealHousehold(in: context, container: container)
        // Yesterday's too: a day further west isn't over yet, and string keys
        // sort as days do.
        let from = MealDay(now, in: calendar).adding(days: -1).key
        let entries = (try? context.fetch(SharedMealEntry.fetchRequest(predicate: NSPredicate(format: "dayKey >= %@", from)))) ?? []
        let meals = entries.filter { !$0.isGone && household.shows($0.planner) }.compactMap(PlannedMeal.init)
        guard meals.contains(where: { !$0.prep.isEmpty }) else { return [] }
        let people = household.visible.flatMap { $0.people ?? [] }.compactMap(MealPerson.init)
        let ideas = household.visible.flatMap { $0.ideas ?? [] }.compactMap(MealIdea.init)
        return MealPrepPlanner.tasks(
            meals: meals, ideas: ideas, roster: MealRoster(people), times: household.times, covers: covers, asOf: now, calendar: calendar
        )
    }

    nonisolated static func request(for alert: MealPrepPlanner.Alert, calendar: Calendar = .current) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = alert.title
        content.body = alert.body
        content.sound = .default
        content.categoryIdentifier = categoryIdentifier
        content.threadIdentifier = categoryIdentifier
        // Read by Core's notification delegate: a tap opens Meals on the meal,
        // and it's never logged as a shared change.
        content.userInfo = [
            SharedChangeNotifications.moduleUserInfoKey: "meals",
            SharedChangeNotifications.destinationUserInfoKey: alert.destination,
            SharedChangeNotifications.reminderUserInfoKey: true,
            // Eight o'clock comes whether or not the plan is on screen.
            SharedChangeNotifications.ringsOnScreenUserInfoKey: true,
        ]
        let date = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: alert.date)
        return UNNotificationRequest(identifier: alert.identifier, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: date, repeats: false))
    }

    struct Change: Equatable {
        var removing: [String] = []
        var adding: [UNNotificationRequest] = []
    }

    /// Only what's different: taking everything away first could lose the one
    /// due that very minute. Adding one under the same name replaces it.
    nonisolated static func plan(pending: [UNNotificationRequest], wanted: [UNNotificationRequest]) -> Change {
        let names = Set(wanted.map(\.identifier))
        return Change(
            removing: pending.map(\.identifier).filter { !names.contains($0) },
            adding: wanted.filter { request in !pending.contains { isSame($0, request) } }
        )
    }

    private nonisolated static func isSame(_ lhs: UNNotificationRequest, _ rhs: UNNotificationRequest) -> Bool {
        func date(_ request: UNNotificationRequest) -> [Int?] {
            let parts = (request.trigger as? UNCalendarNotificationTrigger)?.dateComponents
            return [parts?.year, parts?.month, parts?.day, parts?.hour, parts?.minute]
        }
        return lhs.identifier == rhs.identifier && date(lhs) == date(rhs)
            && lhs.content.title == rhs.content.title && lhs.content.body == rhs.content.body
            && NSDictionary(dictionary: lhs.content.userInfo).isEqual(to: rhs.content.userInfo)
    }

    // MARK: - Permission

    /// Asked when somebody saves a meal with a step on it, which is when it's
    /// plain what for.
    static func askForPermission() async {
        guard isEnabled(), await SharedChangeNotifications.isUndetermined() else { return }
        if await SharedChangeNotifications.requestAuthorization() { await reschedule() }
    }

    /// Whether a reminder will be heard on this device.
    enum Hearing: Equatable, Sendable {
        case on
        /// Nobody has asked for permission here yet.
        case notAsked
        /// Refused, or turned off in the system's Settings.
        case denied
        /// Turned off with this tracker's own switch.
        case switchedOff

        var notice: String? {
            switch self {
            case .on: nil
            case .notAsked: "Reminders aren’t on for this device yet."
            case .denied: "Notifications are off for Multitrack, so this device won’t remind you. Turn them on in Settings."
            case .switchedOff: "Prep reminders are off on this device."
            }
        }
    }

    static func hearing() async -> Hearing {
        guard isEnabled() else { return .switchedOff }
        if await SharedChangeNotifications.isUndetermined() { return .notAsked }
        return await SharedChangeNotifications.isAuthorized() ? .on : .denied
    }
}
