import Core
import CoreData
import Foundation
import Observation
import UserNotifications

/// What to remind about and when, as plain values.
enum CardPerkPlanner {
    /// iOS keeps 64 pending for the whole app; see `FinanceMonthReminder.monthsAhead`.
    static let maximumPending = 6
    static let identifierPrefix = "finance.cardPerk."
    static let hour = 10
    /// The second time a perk is brought up: with today, three days left.
    static let lastCallDays = 3

    struct Alert: Equatable {
        let identifier: String
        let date: Date
        let title: String
        let body: String
        /// What the app's icon should say from then on.
        let badge: Int

        /// Changes the number on the icon, and shows and plays nothing.
        var isBadgeOnly: Bool { title.isEmpty }
    }

    /// One notification for all of a day's perks, shortly before each is lost
    /// and again just before. Later turns are planned too, as if unused, for
    /// someone who doesn't open the app for a while.
    ///
    /// Between them, a silent one at midnight on any day the number changes: a
    /// used monthly perk is back on the 1st, and with the app closed nothing
    /// else would put it on the icon that day.
    static func alerts(_ book: CardPerkBook, reminds: Bool = true, badges: Bool = true, asOf now: Date = .now, limit: Int = maximumPending) -> [Alert] {
        let calendar = FinanceCalendar.calendar
        let today = FinanceCalendar.startOfDay(now)
        var alerts: [Alert] = []
        var count = book.due(asOf: now).count
        // Half a year of days is enough for a yearly perk's month of warning
        // to be planned long before it's needed.
        for offset in 0..<190 where alerts.count < limit {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
            let open = book.tasks(asOf: day)
            let due = open.filter { $0.isDue(asOf: day) }.count
            if badges, offset > 0, due != count {
                alerts.append(Alert(identifier: identifierPrefix + "badge." + FinanceCalendar.dayString(day), date: day, title: "", body: "", badge: due))
            }
            count = due
            guard reminds, alerts.count < limit,
                  let fire = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day), fire > now
            else { continue }
            let firsts = open.filter { $0.remindFrom == day }
            let lasts = open.filter { task in
                task.lastDay.flatMap { calendar.date(byAdding: .day, value: 1 - lastCallDays, to: $0) } == day
            }
            let tasks = lasts + firsts.filter { first in !lasts.contains { $0.id == first.id } }
            guard let first = tasks.first else { continue }
            alerts.append(Alert(
                identifier: identifierPrefix + FinanceCalendar.dayString(day),
                date: fire,
                title: tasks.count == 1 ? title(first) : "\(tasks.count) card perks to use soon",
                body: tasks.count == 1 ? body(first, asOf: fire) : list(tasks, asOf: fire),
                badge: due
            ))
        }
        return alerts
    }

    private static func title(_ task: PerkTask) -> String {
        task.isCardUse ? "\(task.title) soon" : "Use your \(task.title)"
    }

    /// Never an amount, like every Finance notification.
    private static func body(_ task: PerkTask, asOf now: Date) -> String {
        task.isCardUse
            ? "One purchase by \(task.dayText(asOf: now)) keeps the card active."
            : "On \(task.card), by \(task.dayText(asOf: now))."
    }

    private static func list(_ tasks: [PerkTask], asOf now: Date) -> String {
        let named = tasks.prefix(3).map { "\($0.title) by \($0.dayText(asOf: now))" }
        let rest = tasks.count - named.count
        return (named + (rest > 0 ? ["\(rest) more"] : [])).joined(separator: ", ")
    }
}

/// Plans card perks' reminders on this device and keeps the number on the
/// app's icon, from the cards everybody shares. The same shape as Meals'
/// `MealPrepReminders`: afresh at launch, on leaving the app, and a moment
/// after anything in Finance changes, a partner's tick included.
@MainActor
@Observable
public final class CardPerkReminders {
    public static let shared = CardPerkReminders()

    public nonisolated static let enabledKey = "finance.cardPerkReminders"
    public nonisolated static let badgeKey = "finance.cardPerkBadge"
    /// Whose cards this device is told about; empty for everyone's. Not
    /// synced: each partner's phone is theirs.
    public nonisolated static let ownerKey = "finance.cardPerkOwner"

    /// How many there are to use now: the number on the app's icon, and on
    /// the way from the home screen to Perks.
    public private(set) var dueCount = 0

    @ObservationIgnored private var container: NSPersistentCloudKitContainer?
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []
    @ObservationIgnored private var running: Task<Void, Never>?
    @ObservationIgnored private var pending: Task<Void, Never>?

    private init() {}

    private nonisolated static func isOn(_ key: String) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }

    public nonisolated static var owner: String { UserDefaults.standard.string(forKey: ownerKey) ?? "" }

    public func start(container: NSPersistentCloudKitContainer) {
        guard self.container !== container else { return }
        self.container = container
        observers.forEach(NotificationCenter.default.removeObserver)
        let sources: [(Notification.Name, AnyObject?)] = [
            (.NSManagedObjectContextDidSave, container.viewContext),
            (.NSManagedObjectContextObjectsDidChange, container.viewContext),
            (.NSPersistentStoreRemoteChange, container.persistentStoreCoordinator),
            (.NSCalendarDayChanged, nil),
        ]
        observers = sources.map { name, object in
            NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { _ in
                MainActor.assumeIsolated { CardPerkReminders.shared.changed() }
            }
        }
        changed()
    }

    public func changed() {
        guard pending == nil, container != nil else { return }
        pending = Task {
            try? await Task.sleep(for: .seconds(1))
            pending = nil
            await reschedule()
        }
    }

    /// One at a time, as Meals' are.
    public func reschedule(asOf now: Date = .now) async {
        let previous = running
        let task = Task {
            await previous?.value
            await perform(asOf: now)
        }
        running = task
        await task.value
    }

    private func perform(asOf now: Date) async {
        guard let container else { return }
        let center = UNUserNotificationCenter.current()
        let reminds = Self.isOn(Self.enabledKey)
        let showsBadge = Self.isOn(Self.badgeKey)
        let canPost = reminds || showsBadge ? await SharedChangeNotifications.isAuthorized() : false
        let own = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(CardPerkPlanner.identifierPrefix) }
        // Someone who allowed notifications before the app had a number to put
        // on its icon: iOS adds that without asking again.
        if await center.notificationSettings().badgeSetting == .notSupported, await SharedChangeNotifications.isAuthorized() {
            _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
        }
        let book = CardPerkBook.shown(in: container, asOf: now)
        let due = book.due(asOf: now).count
        if dueCount != due { dueCount = due }
        // Off the main thread: it goes through half a year, a day at a time.
        let alerts = canPost ? await Task.detached { CardPerkPlanner.alerts(book, reminds: reminds, badges: showsBadge, asOf: now) }.value : []
        let names = Set(alerts.map(\.identifier))
        center.removePendingNotificationRequests(withIdentifiers: own.filter { !names.contains($0) })
        for alert in alerts { try? await center.add(Self.request(for: alert, showsBadge: showsBadge)) }
        // Ignored by the system without permission for it.
        try? await center.setBadgeCount(showsBadge ? due : 0)
    }

    nonisolated static func request(for alert: CardPerkPlanner.Alert, showsBadge: Bool) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        if !alert.isBadgeOnly {
            content.title = alert.title
            content.body = alert.body
            content.sound = .default
        }
        content.threadIdentifier = "finance.cardPerk"
        if showsBadge { content.badge = NSNumber(value: alert.badge) }
        content.userInfo = [
            SharedChangeNotifications.moduleUserInfoKey: "finance",
            SharedChangeNotifications.destinationUserInfoKey: CardPerksRouter.destination,
            SharedChangeNotifications.reminderUserInfoKey: true,
        ]
        let date = FinanceCalendar.calendar.dateComponents([.year, .month, .day, .hour, .minute], from: alert.date)
        return UNNotificationRequest(identifier: alert.identifier, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: date, repeats: false))
    }

    /// Asked when somebody saves a perk, which is when it's plain what for.
    func askForPermission() async {
        guard Self.isOn(Self.enabledKey) || Self.isOn(Self.badgeKey), await SharedChangeNotifications.isUndetermined() else { return }
        if await SharedChangeNotifications.requestAuthorization() { await reschedule() }
    }

    /// Everything this device is told about, for the widget.
    public var book: CardPerkBook { container.map { CardPerkBook.shown(in: $0) } ?? CardPerkBook() }
}

/// Opens Card Perks from outside Finance: a tapped reminder, the widget, or
/// its tile. Finance's root view presents it and clears this.
@MainActor
@Observable
public final class CardPerksRouter {
    public static let shared = CardPerksRouter()
    public nonisolated static let destination = "finance.cardPerks"
    /// What the Home Screen widget calls it, beside the trackers' own ids.
    public nonisolated static let trackerID = "perks"
    public var isPending = false
    private init() {}

    /// Whether `destination` was this one.
    public func open(destination: String) -> Bool {
        guard destination == Self.destination else { return false }
        isPending = true
        return true
    }
}

public extension CardPerkBook {
    /// What this device is told about, of the household Finance shows.
    @MainActor
    static func shown(in container: NSPersistentCloudKitContainer, asOf now: Date = .now) -> CardPerkBook {
        let households = (try? container.viewContext.fetch(SharedFinanceHousehold.fetchRequest())) ?? []
        return CardPerkBook(household: FinanceHouseholdResolver.forDisplay(among: households, container: container), owner: CardPerkReminders.owner, asOf: now)
    }

    /// "3 to use", and what's left to use with the last day for each.
    func widgetDetail(asOf now: Date) -> WidgetSnapshot.Detail {
        let tasks = tasks(asOf: now)
        let due = tasks.filter { $0.isDue(asOf: now) }.count
        let headline = if perks.isEmpty && tasks.isEmpty { "No perks yet" } else if due > 0 { "\(due) to use" } else if tasks.isEmpty { "All used" } else { "Nothing due soon" }
        return .init(headline: headline, lines: tasks.prefix(7).map { WidgetLine($0.title, value: $0.dayText(asOf: now)) }, count: due)
    }
}
