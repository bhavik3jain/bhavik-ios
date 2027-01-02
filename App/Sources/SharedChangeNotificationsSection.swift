import Core
import FinanceTracker
import MealTracker
import SwiftUI

/// Settings' Notifications section: "Changes to shared items", plus one
/// switch per tracker that can be shared. See Core's
/// `SharedChangeNotifications` for what is sent and when.
///
/// The switches also drive iCloud's own alerts (`SharedChangeServerAlerts`).
/// Those are subscriptions on the iCloud account, not settings on this
/// device: turning the main switch off deletes them for every device, and
/// turning it on (or changing a tracker's switch) rebuilds them from this
/// device's choices.
///
/// The main switch shows on only when the setting is on *and* the system
/// permission is granted — a switch that reads on while iOS silently drops
/// every notification would be a lie. Turning it on is also the one place
/// outside sharing itself that asks for that permission.
struct SharedChangeNotificationsSection: View {
    /// The trackers whose data can be shared — the Core Data ones, each
    /// with a `SharedChangeNotifier` started in `BhavikApp`.
    static let modules: [SelectedModule] = [.trips, .explore, .fuel, .finance, .tv, .recipes, .todo, .meals, .fantasy]

    @AppStorage(SharedChangeNotifications.enabledKey) private var enabled = true
    @State private var authorized = false
    @State private var denied = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Section {
            // The setter is a closure literal, not the bare `setEnabled`
            // method reference: Xcode 26.6 (Swift 6.3.3) crashed in IRGen
            // emitting the reabstraction thunk from that main-actor method to
            // Binding's `@isolated(any) @Sendable (Value) -> Void` setter, and
            // CI's "Build the app" step died with exit 65. A closure is emitted
            // straight at the setter's type, so no thunk is needed.
            Toggle(isOn: Binding(get: { enabled && authorized }, set: { setEnabled($0) })) {
                Label("Changes to shared items", systemImage: "bell.badge")
            }
            if enabled && authorized {
                ForEach(Self.modules) { module in
                    ModuleNotificationToggle(module: module)
                }
            }
            // Always reachable — most of all when something above is off.
            NavigationLink {
                NotificationStatusView()
            } label: {
                Label("Notification Status", systemImage: "stethoscope")
            }
        } header: {
            Text("Notifications")
        } footer: {
            if denied {
                Text("Notifications are turned off for this app. Turn them on in the Settings app to hear when someone changes something you share.")
            } else {
                Text("A notification when someone you share a trip, your trip ideas, a car, guide, household, watch list, cookbook, to-do list, meal plan or league with changes it. iCloud sends a short alert even when the app is closed, to every device on your Apple Account; the app adds who changed what once it has downloaded the change, which may not be until you next open it.")
            }
        }
        .task { await refresh() }
        // Coming back from the Settings app, where the permission may have
        // just been turned on or off.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await refresh() } }
        }
    }

    private func setEnabled(_ isOn: Bool) {
        enabled = isOn
        guard isOn else {
            SharedChangeServerAlerts.shared.removeAll()
            return
        }
        Task {
            _ = await SharedChangeNotifications.requestAuthorization()
            await refresh()
            // After the permission answer: the pass only creates
            // subscriptions once notifications can actually be shown here.
            SharedChangeServerAlerts.shared.sync(force: true)
        }
    }

    private func refresh() async {
        authorized = await SharedChangeNotifications.isAuthorized()
        denied = await SharedChangeNotifications.isDenied()
    }
}

private struct ModuleNotificationToggle: View {
    let module: SelectedModule
    @AppStorage private var isOn: Bool

    init(module: SelectedModule) {
        self.module = module
        _isOn = AppStorage(wrappedValue: true, SharedChangeNotifications.moduleEnabledKey(module.rawValue))
    }

    var body: some View {
        Toggle(module.accent.name, isOn: $isOn)
            .onChange(of: isOn) { SharedChangeServerAlerts.shared.sync(force: true) }
    }
}

/// The trackers' own reminders, on this device only: Finance's on
/// the 1st and before a card perk is lost, Meals' on Saturday and before each prep step. Their own section: they aren't about shared
/// changes, and work with nothing shared at all. See `FinanceMonthReminder`,
/// `MealPlanReminder` and `MealPrepReminders`.
struct TrackerRemindersSection: View {
    @AppStorage(FinanceMonthReminder.enabledKey) private var finance = true
    @AppStorage(CardPerkReminders.enabledKey) private var perks = true
    @AppStorage(CardPerkReminders.badgeKey) private var perksBadge = true
    @AppStorage(MealPlanReminder.enabledKey) private var meals = true
    @AppStorage(MealPrepReminders.enabledKey) private var mealPrep = true

    var body: some View {
        Section {
            Toggle(isOn: $finance) {
                Label("Monthly Finance reminder", systemImage: "calendar.badge.clock")
            }
            .onChange(of: finance) { Task { await FinanceMonthReminder.reschedule() } }
            Toggle(isOn: $perks) {
                Label("Card perk reminders", systemImage: "creditcard")
            }
            .onChange(of: perks) { Task { await CardPerkReminders.shared.reschedule() } }
            Toggle(isOn: $perksBadge) {
                Label("Perks due on the app icon", systemImage: "app.badge")
            }
            .onChange(of: perksBadge) { Task { await CardPerkReminders.shared.reschedule() } }
            Toggle(isOn: $meals) {
                Label("Weekly meal plan reminder", systemImage: "fork.knife")
            }
            .onChange(of: meals) { Task { await MealPlanReminder.reschedule() } }
            Toggle(isOn: $mealPrep) {
                Label("Meal prep reminders", systemImage: "snowflake")
            }
            .onChange(of: mealPrep) { Task { await MealPrepReminders.reschedule() } }
        } header: {
            Text("Reminders")
        } footer: {
            Text("On the 1st of each month, Finance at 9 AM to fill in the month's balances and points. Card perks at 10 AM, when one is running out and again just before it does. On Saturdays at 10 AM, Meals to plan the week ahead. Meal prep comes when each step is due: thaw, soak and the like. These are for this device only.")
        }
    }
}
