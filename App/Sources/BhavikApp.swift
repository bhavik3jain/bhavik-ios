import Core
import CoreData
import ExploreTracker
import FantasyTracker
import FinanceTracker
import FuelTracker
import GymTracker
import MealTracker
import ParcelTracker
import RecipeTracker
import SwiftData
import SwiftUI
import TodoTracker
import TripTracker
import TVTracker

/// Every module's models: the one list both the real container and the
/// CloudKit schema initializer are built from, so the two can't drift apart.
/// Outside `BhavikApp` because an `App` is main-actor isolated and the
/// initializer reads this from a background task.
enum AppSchema {
    static var models: [any PersistentModel.Type] {
        GymTrackerModule.models + FuelTrackerModule.models + TVTrackerModule.models
            + ParcelTrackerModule.models + TripTrackerModule.models + ExploreTrackerModule.models
    }
}

@main
struct BhavikApp: App {
    /// Named once so the settings screen can ask CloudKit about the same
    /// container the store actually syncs through.
    static let cloudContainerID = "iCloud.com.bhavikjain.trackers"

    let container: ModelContainer
    /// Trips' own Core Data store — the first of the three modules (Trips,
    /// Fuel, Explore) moving off SwiftData onto `CloudSharedStore` for CKShare
    /// support. Threaded to `HomeView` via `.environment(\.managedObjectContext, _)`
    /// below, the same way `.modelContainer(container)` threads the SwiftData
    /// container — see `HomeView.swift` and `TripTrackerModule.rootView(context:)`.
    let tripContainer: NSPersistentCloudKitContainer
    /// Fuel's own Core Data store — the second of the three modules moving
    /// off SwiftData onto `CloudSharedStore`. Threaded to `HomeView` via the
    /// `\.fuelManagedObjectContext` environment key (`Core`'s
    /// `ModuleManagedObjectContexts.swift`) rather than the standard
    /// `\.managedObjectContext` Trips already occupies at this level — see
    /// that file's doc comment for why a second module needs a key of its
    /// own here.
    let fuelContainer: NSPersistentCloudKitContainer
    /// Explore's own Core Data store — the third and last of the three
    /// modules moving off SwiftData onto `CloudSharedStore`. Threaded to
    /// `HomeView` via its own `\.exploreManagedObjectContext` key, the same
    /// reason `fuelContainer` needed one rather than sharing Trips'
    /// `\.managedObjectContext`.
    let exploreContainer: NSPersistentCloudKitContainer
    /// Finance's own Core Data store — built on `CloudSharedStore` from the
    /// start rather than migrated off SwiftData, so a household's balance
    /// sheet, its points included, can be shared via CKShare. Threaded to
    /// `HomeView` via its own `\.financeManagedObjectContext` key, the same
    /// reason `fuelContainer` and `exploreContainer` needed one.
    ///
    /// The store it took over from, the old Points tracker's `PointsStore`, is
    /// opened by nothing any more. Its files here and its records in iCloud
    /// are left where they are on purpose: nothing may delete them.
    let financeContainer: NSPersistentCloudKitContainer
    /// TV's watch lists — a Core Data store beside TV's SwiftData library,
    /// since SwiftData can't share and a list is something two people keep
    /// together (see `TVListModel`). Threaded to `HomeView` via its own
    /// `\.tvListManagedObjectContext` key, the same reason `financeContainer`
    /// needed one.
    let tvListContainer: NSPersistentCloudKitContainer
    /// Recipes' own Core Data store — built on `CloudSharedStore` from the
    /// start, like Finance, so a cookbook can be shared via CKShare. Threaded
    /// to `HomeView` via its own `\.recipesManagedObjectContext` key, the
    /// same reason `financeContainer` needed one.
    let recipesContainer: NSPersistentCloudKitContainer
    /// Recipes as Meals sees them: the list an idea links to, and its prep steps.
    let recipeCatalogue: any RecipeCatalogueProviding
    /// To-Do's own Core Data store — built on `CloudSharedStore` from the
    /// start, like Finance, so a to-do list can be shared via CKShare. Threaded
    /// to `HomeView` via its own `\.todoManagedObjectContext` key, the same
    /// reason `financeContainer` needed one.
    let todoContainer: NSPersistentCloudKitContainer
    /// Meals' own Core Data store — built on `CloudSharedStore` from the
    /// start, like Finance, so a meal plan can be shared via CKShare. Threaded
    /// to `HomeView` via its own `\.mealsManagedObjectContext` key, the same
    /// reason `financeContainer` needed one.
    let mealsContainer: NSPersistentCloudKitContainer
    /// Fantasy's own Core Data store — built on `CloudSharedStore` from the
    /// start, like Finance, so a league can be shared via CKShare. Threaded to
    /// `HomeView` via its own `\.fantasyManagedObjectContext` key, the same
    /// reason `financeContainer` needed one.
    let fantasyContainer: NSPersistentCloudKitContainer
    /// Every store's CloudKit mirroring, and the "refresh from iCloud" that
    /// pull-to-refresh, Settings and the Mac's ⌘R all go through. Built before
    /// any container so it hears each store's launch import. See
    /// `CloudSyncMonitor`'s doc comment.
    let syncMonitor = CloudSyncMonitor(containerID: BhavikApp.cloudContainerID)
    @AppStorage(Appearance.defaultsKey) private var appearanceRaw = Appearance.system.rawValue
    @Environment(\.scenePhase) private var scenePhase
    // Only reason for an app/scene delegate in an otherwise pure SwiftUI App:
    // CKShare-accept has no SwiftUI-native entry point on either platform.
    // See ShareAcceptDelegate.swift. (It also registers for CloudKit's
    // pushes, for the same lack of a SwiftUI entry point.)
    #if os(iOS)
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    #elseif os(macOS)
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    #endif

    init() {
        do {
            let schema = Schema(AppSchema.models)
            #if DEBUG
            // A schema-initialising launch must never open the real store: the
            // point is that it's safe to run on a phone holding real data. An
            // empty in-memory container keeps SwiftUI's environment satisfied.
            // `-TripAdvisorProbe YES` takes the same path: its made-up trip
            // lives in the in-memory Trips store, and a Mac's Debug build
            // otherwise opens the user's real iCloud data. So does
            // `-InMemoryStores YES` (see `InMemoryStoresLaunch`), and
            // `-FinanceAdvisorProbe YES`, whose seeded household lives in the
            // in-memory Finance store for the same reason as the Trips probe's.
            // `-MealAdvisorProbe YES` seeds the in-memory Meals store likewise.
            // `-ShareProbe YES` shares cars of its own in a store of its own
            // against iCloud Development, and must never open the real ones.
            if CloudKitSchemaInitializer.isRequested || TripAdvisorProbe.isRequested
                || FinanceAdvisorProbe.isRequested || MealAdvisorProbe.isRequested || InMemoryStoresLaunch.isRequested || ShareProbe.isRequested {
                let scratch = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
                container = try ModelContainer(for: schema, configurations: [scratch])
                // Same reasoning, for Trips' and Fuel's Core Data stores: a
                // schema-probing launch must never touch the real store,
                // these included.
                tripContainer = CloudSharedStore.makeContainer(
                    name: "TripStore",
                    model: TripModel.make(),
                    containerID: Self.cloudContainerID,
                    inMemory: true
                )
                fuelContainer = CloudSharedStore.makeContainer(
                    name: "FuelStore",
                    model: FuelModel.make(),
                    containerID: Self.cloudContainerID,
                    inMemory: true
                )
                exploreContainer = CloudSharedStore.makeContainer(
                    name: "ExploreStore",
                    model: GuideModel.make(),
                    containerID: Self.cloudContainerID,
                    inMemory: true
                )
                financeContainer = CloudSharedStore.makeContainer(
                    name: "FinanceStore",
                    model: FinanceModel.make(),
                    containerID: Self.cloudContainerID,
                    inMemory: true
                )
                tvListContainer = CloudSharedStore.makeContainer(
                    name: "TVListStore",
                    model: TVListModel.make(),
                    containerID: Self.cloudContainerID,
                    inMemory: true
                )
                recipesContainer = CloudSharedStore.makeContainer(
                    name: "RecipeStore",
                    model: RecipeModel.make(),
                    containerID: Self.cloudContainerID,
                    inMemory: true
                )
                todoContainer = CloudSharedStore.makeContainer(
                    name: "TodoStore",
                    model: TodoModel.make(),
                    containerID: Self.cloudContainerID,
                    inMemory: true
                )
                mealsContainer = CloudSharedStore.makeContainer(
                    name: "MealStore",
                    model: MealModel.make(),
                    containerID: Self.cloudContainerID,
                    inMemory: true
                )
                fantasyContainer = CloudSharedStore.makeContainer(
                    name: "FantasyStore",
                    model: FantasyModel.make(),
                    containerID: Self.cloudContainerID,
                    inMemory: true
                )
                recipeCatalogue = RecipeTrackerModule.catalogue(context: recipesContainer.viewContext, container: recipesContainer)
                if InMemoryStoresLaunch.isRequested { Self.startPrepReminders(meals: mealsContainer) }
                if TripAdvisorProbe.isRequested {
                    TripAdvisorProbeRunner.start(context: tripContainer.viewContext)
                }
                // Started from `init` for the Trips probe's reason (see
                // `TripAdvisorProbeRunner`): a window's `.task` may never run.
                if FinanceAdvisorProbe.isRequested {
                    FinanceAdvisorProbe.start(context: financeContainer.viewContext, container: financeContainer)
                }
                if MealAdvisorProbe.isRequested {
                    MealAdvisorProbe.start(context: mealsContainer.viewContext, container: mealsContainer)
                }
                if ShareProbe.isRequested {
                    ShareProbe.start(containerID: Self.cloudContainerID, monitor: syncMonitor)
                }
                #if os(macOS)
                // It touches no store, so it runs here too: started only from
                // the real-store path, it never ran on this Mac's unsigned
                // builds, which can only launch with `-InMemoryStores YES`.
                MacFinanceNumbers.runProbeIfRequested()
                #endif
                // `-SharedChangeProbe finance`: a made-up partner's burst of
                // edits, posted as a real notification. The real path above
                // installs the delegate in startSharedChangeNotifications.
                if UserDefaults.standard.string(forKey: "SharedChangeProbe") == SelectedModule.finance.rawValue {
                    SharedChangeNotifications.install()
                    SharedChangeNotifications.postProbe(
                        moduleID: SelectedModule.finance.rawValue,
                        moduleName: SelectedModule.finance.accent.name,
                        rootTitle: "Household",
                        actions: [
                            "updated First Bank Checking for October 2026",
                            "updated Online Brokerage for October 2026",
                            "added a transaction at Corner Market",
                            "added a transaction at Gas Station",
                            "changed the Groceries budget for October 2026",
                            "updated Plan Provider 401(k) for October 2026",
                            "changed Gold coin",
                            "updated Car loan for October 2026",
                        ]
                    )
                }
                if UserDefaults.standard.bool(forKey: "AlertSubscriptionProbe") {
                    let containerID = Self.cloudContainerID
                    Task {
                        for line in await SharedChangeServerAlerts.runProbe(containerID: containerID) {
                            print("[AlertSubscriptionProbe] \(line)")
                        }
                        print("[AlertSubscriptionProbe] done")
                        exit(0)
                    }
                }
                // TV's new-episode alerts on the in-memory store, and
                // `-TVEpisodeAlertProbe YES`, which only ever runs here.
                TVEpisodeAlertsLaunch.start(container: container, inMemory: true, syncMonitor: nil)
                return
            }
            #endif
            let configuration = ModelConfiguration(
                schema: schema,
                cloudKitDatabase: .private(Self.cloudContainerID)
            )
            container = try ModelContainer(for: schema, configurations: [configuration])

            tripContainer = CloudSharedStore.makeContainer(
                name: "TripStore",
                model: TripModel.make(),
                containerID: Self.cloudContainerID
            )
            // "CD_SharedTrip" — CloudKitSchemaInitializer.swift's own "CD_" +
            // entity name convention for Core Data record types (TripModel's
            // Trip entity is named "SharedTrip", not "Trip" — see
            // TripModel.swift), so an incoming share invitation for a Trip
            // routes to this container.
            Self.acceptShares(of: "CD_SharedTrip", into: tripContainer, for: .trips)
            // Trips' second share root: the list of trip ideas.
            Self.acceptShares(of: "CD_SharedTripWishList", into: tripContainer, for: .trips)

            fuelContainer = CloudSharedStore.makeContainer(
                name: "FuelStore",
                model: FuelModel.make(),
                containerID: Self.cloudContainerID
            )
            // "CD_SharedVehicle" — same "CD_" + entity name convention, for
            // Fuel's CKShare root (FuelModel's Vehicle entity is named
            // "SharedVehicle", not "Vehicle" — see FuelModel.swift).
            Self.acceptShares(of: "CD_SharedVehicle", into: fuelContainer, for: .fuel)

            exploreContainer = CloudSharedStore.makeContainer(
                name: "ExploreStore",
                model: GuideModel.make(),
                containerID: Self.cloudContainerID
            )
            // "CD_SharedGuide" — same "CD_" + entity name convention, for
            // Explore's CKShare root (GuideModel's Guide entity is named
            // "SharedGuide", not "Guide" — see GuideModel.swift).
            Self.acceptShares(of: "CD_SharedGuide", into: exploreContainer, for: .explore)

            financeContainer = CloudSharedStore.makeContainer(
                name: "FinanceStore",
                model: FinanceModel.make(),
                containerID: Self.cloudContainerID
            )
            // "CD_SharedFinanceHousehold" — same "CD_" + entity name
            // convention, for Finance's CKShare root (a household, so every
            // owner, account and month under it shares with it — see
            // FinanceModel.swift).
            Self.acceptShares(of: "CD_SharedFinanceHousehold", into: financeContainer, for: .finance)

            // An invitation to the old Points tracker's household, tapped after
            // it's gone: told apart so it says where points are now.
            ShareAcceptRouter.shared.retire(shareType: "CD_SharedPointsHousehold", moduleName: "Points", nowIn: SelectedModule.finance.accent.name)

            tvListContainer = CloudSharedStore.makeContainer(
                name: "TVListStore",
                model: TVListModel.make(),
                containerID: Self.cloudContainerID
            )
            // "CD_SharedWatchList" — same "CD_" + entity name convention, for
            // TV's CKShare root (one list, so every title on it shares with it
            // — see TVListModel.swift).
            Self.acceptShares(of: "CD_SharedWatchList", into: tvListContainer, for: .tv)

            recipesContainer = CloudSharedStore.makeContainer(
                name: "RecipeStore",
                model: RecipeModel.make(),
                containerID: Self.cloudContainerID
            )
            // "CD_SharedCookbook" — same "CD_" + entity name convention, for
            // Recipes' CKShare root (the cookbook, so every recipe, way and
            // cook under it shares with it — see RecipeModel.swift).
            Self.acceptShares(of: "CD_SharedCookbook", into: recipesContainer, for: .recipes)

            recipeCatalogue = RecipeTrackerModule.catalogue(context: recipesContainer.viewContext, container: recipesContainer)

            todoContainer = CloudSharedStore.makeContainer(
                name: "TodoStore",
                model: TodoModel.make(),
                containerID: Self.cloudContainerID
            )
            // "CD_SharedTodoList" — same "CD_" + entity name convention, for
            // To-Do's CKShare root (the list, so every to-do in it, the week
            // and At Some Point alike, shares with it — see TodoModel.swift).
            Self.acceptShares(of: "CD_SharedTodoList", into: todoContainer, for: .todo)

            mealsContainer = CloudSharedStore.makeContainer(
                name: "MealStore",
                model: MealModel.make(),
                containerID: Self.cloudContainerID
            )
            // "CD_SharedMealPlanner" — same "CD_" + entity name convention, for
            // Meals' CKShare root (the planner, so every week, person and idea
            // under it shares with it — see MealModel.swift).
            Self.acceptShares(of: "CD_SharedMealPlanner", into: mealsContainer, for: .meals)

            fantasyContainer = CloudSharedStore.makeContainer(
                name: "FantasyStore",
                model: FantasyModel.make(),
                containerID: Self.cloudContainerID
            )
            // "CD_SharedFantasyLeague" — same "CD_" + entity name convention,
            // for Fantasy's CKShare root (the league, so every season and
            // manager in it shares with it — see FantasyModel.swift).
            Self.acceptShares(of: "CD_SharedFantasyLeague", into: fantasyContainer, for: .fantasy)

            for container in [
                tripContainer, fuelContainer, exploreContainer, financeContainer, tvListContainer, recipesContainer,
                todoContainer, mealsContainer, fantasyContainer,
            ] {
                syncMonitor.track(container)
            }
            // After every registration and every `track` above: it listens to
            // their shared stores, and accepts any invitation that had to wait
            // for one to be rebuilt (Core's SharedStoreRepairs).
            ShareAcceptRouter.shared.start(monitor: syncMonitor)
            #if DEBUG
            CloudSyncRefreshProbe.scheduleIfRequested(syncMonitor)
            #if os(macOS)
            MacFinanceNumbers.runProbeIfRequested()
            #endif
            #endif
            Self.startSharedChangeNotifications(
                trips: tripContainer,
                fuel: fuelContainer,
                explore: exploreContainer,
                finance: financeContainer,
                tvLists: tvListContainer,
                recipes: recipesContainer,
                todos: todoContainer,
                meals: mealsContainer,
                fantasy: fantasyContainer
            )
            Self.startPrepReminders(meals: mealsContainer)
            // Card perks: their reminders, and the number on the app's icon.
            CardPerkReminders.shared.start(container: financeContainer)
            Task { await FinanceMonthReminder.removeRetiredPointsReminder() }
            // TV's new-episode alerts, and on iOS their background refresh,
            // which must be registered before launch finishes.
            TVEpisodeAlertsLaunch.start(container: container, inMemory: false, syncMonitor: syncMonitor)
        } catch {
            fatalError("Failed to create ModelContainer: \(error)")
        }
    }

    /// Plans this device's meal prep reminders, now and after every change to
    /// the plan, a partner's included. Recipes says first what it will remind
    /// of by itself, or an evening reminder set before Meals knew about them
    /// came twice until Recipes was next opened.
    private static func startPrepReminders(meals: NSPersistentCloudKitContainer) {
        RecipeTrackerModule.publishPrepCoverage()
        MealPrepReminders.start(container: meals)
    }

    /// Registers a tracker's share root with the router that accepts
    /// invitations, along with the tracker's name for what it then says.
    private static func acceptShares(of recordType: String, into container: NSPersistentCloudKitContainer, for module: SelectedModule) {
        ShareAcceptRouter.shared.register(
            recordTypePrefix: recordType,
            container: container,
            moduleID: module.rawValue,
            moduleName: module.accent.name
        )
    }

    /// Local notifications when someone this user shares with changes
    /// something — see Core's `SharedChangeNotifier`. One notifier per
    /// sharing container, each with its module's own wording and the
    /// `SelectedModule` a tap opens. Only on the real stores: the
    /// schema-initialising launch returns before reaching this.
    ///
    /// The same table configures iCloud's own alerts
    /// (`SharedChangeServerAlerts`), which reach a device whose app isn't
    /// running. Those need each module's share-root entity — the name its
    /// `ShareAcceptRouter` registration above spells as "CD_" + entity.
    private static func startSharedChangeNotifications(
        trips: NSPersistentCloudKitContainer,
        fuel: NSPersistentCloudKitContainer,
        explore: NSPersistentCloudKitContainer,
        finance: NSPersistentCloudKitContainer,
        tvLists: NSPersistentCloudKitContainer,
        recipes: NSPersistentCloudKitContainer,
        todos: NSPersistentCloudKitContainer,
        meals: NSPersistentCloudKitContainer,
        fantasy: NSPersistentCloudKitContainer
    ) {
        SharedChangeNotifications.install()
        let notifiers: [(NSPersistentCloudKitContainer, SelectedModule, [String], SharedChangeDescriber)] = [
            (trips, .trips, ["SharedTrip", "SharedTripWishList"], TripTrackerModule.describeSharedChange),
            (fuel, .fuel, ["SharedVehicle"], FuelTrackerModule.describeSharedChange),
            (explore, .explore, ["SharedGuide"], ExploreTrackerModule.describeSharedChange),
            (finance, .finance, ["SharedFinanceHousehold"], FinanceTrackerModule.describeSharedChange),
            (tvLists, .tv, ["SharedWatchList"], TVTrackerModule.describeSharedChange),
            (recipes, .recipes, ["SharedCookbook"], RecipeTrackerModule.describeSharedChange),
            (todos, .todo, ["SharedTodoList"], TodoTrackerModule.describeSharedChange),
            (meals, .meals, ["SharedMealPlanner"], MealTrackerModule.describeSharedChange),
            (fantasy, .fantasy, ["SharedFantasyLeague"], FantasyTrackerModule.describeSharedChange),
        ]
        for (container, module, _, describe) in notifiers {
            SharedChangeNotifier.start(
                container: container,
                moduleID: module.rawValue,
                moduleName: module.accent.name,
                // Finance's also tells this device "September's report is
                // ready" when a month is finished on another one. The
                // notifier's copy only: iCloud's alerts below call the
                // describer just to look up a household's title.
                describe: module == .finance
                    ? FinanceReportReady.watching(
                        describe,
                        moduleID: module.rawValue,
                        moduleName: module.accent.name,
                        isEnabled: { FinanceIntelligenceStore.storedPreferences().notifyWhenReady }
                    )
                    : describe
            )
            // Keeps the app alive after a save until it's uploaded, so a
            // partner hears about it even if the app is left at once.
            CloudExportKeeper.start(container: container, moduleID: module.rawValue)
        }
        SharedChangeServerAlerts.shared.configure(
            containerID: cloudContainerID,
            sources: notifiers.map { container, module, rootEntities, describe in
                SharedChangeServerAlerts.Source(
                    container: container,
                    moduleID: module.rawValue,
                    moduleName: module.accent.name,
                    rootEntityNames: rootEntities,
                    describe: describe
                )
            }
        )
    }

    /// On the way out too, and not only on the way in: time passes between,
    /// and of more steps than iOS has room for only the soonest are pending.
    /// Does nothing on a launch that never started them, such as a probe's.
    private func replanPrepReminders(for phase: ScenePhase) {
        #if os(iOS)
        // On the phone that's only a moment on the way to one of the others;
        // on the Mac, a window that lost the front is as far as leaving goes.
        if phase == .inactive { return }
        #endif
        Task { await MealPrepReminders.reschedule() }
        Task { await CardPerkReminders.shared.reschedule() }
    }

    var body: some Scene {
        WindowGroup {
            Group {
                #if DEBUG
                if CloudKitSchemaInitializer.isRequested {
                    CloudKitSchemaInitializerView(containerID: Self.cloudContainerID)
                } else if TripAdvisorProbe.isRequested {
                    Text("Trips advisor probe running: the report goes to the console.")
                        .padding()
                } else if FinanceAdvisorProbe.isRequested {
                    Text("Finance advisor probe running: the report goes to the console.")
                        .padding()
                } else if MealAdvisorProbe.isRequested {
                    Text("Meals advisor probe running: the report goes to the console.")
                        .padding()
                } else if ShareProbe.isRequested {
                    Text("Share probe running: the report goes to the console.")
                        .padding()
                } else {
                    HomeView()
                        .preferredColorScheme(Appearance.stored(appearanceRaw).colorScheme)
                        .modifier(TripsIntelligenceSetting())
                        .modifier(WeatherStub())
                        .modifier(TripAdvisorStub())
                        #if os(macOS)
                        .frame(minWidth: 900, minHeight: 600)
                        #endif
                }
                #else
                HomeView()
                    .preferredColorScheme(Appearance.stored(appearanceRaw).colorScheme)
                    .modifier(TripsIntelligenceSetting())
                    #if os(macOS)
                    .frame(minWidth: 900, minHeight: 600)
                    #endif
                #endif
            }
            // Finance's settings, the stub and the report-ready tap, on every
            // branch: an environment value nobody set reads its default, and
            // the report-ready tap must be heard whatever the window shows.
            .modifier(FinanceAppEnvironment())
            .modifier(MealsAppEnvironment())
        }
        .providingStores(of: self)
        // Launch and every return to the foreground: the moments a rename,
        // a new share or a partner leaving has most likely synced in. Cheap
        // when nothing changed — see SharedChangeServerAlerts.
        .onChange(of: scenePhase, initial: true) { _, phase in
            replanPrepReminders(for: phase)
            guard phase == .active else { return }
            #if DEBUG
            // The probe runs on made-up data and must leave the account's
            // real subscriptions alone.
            if TripAdvisorProbe.isRequested || FinanceAdvisorProbe.isRequested || InMemoryStoresLaunch.isRequested
                || MealAdvisorProbe.isRequested || ShareProbe.isRequested { return }
            #endif
            SharedChangeServerAlerts.shared.sync()
        }
        #if os(macOS)
        // A left-over default-sized window reads as an unfinished iPhone app
        // squeezed onto a Mac; the sidebar, a three-column Overview and a
        // trip's Plan beside its Ideas inspector all want the width.
        .defaultSize(width: 1280, height: 800)
        .commands {
            TrackerCommands()
            CloudSyncCommands(monitor: syncMonitor)
        }
        #endif

        #if os(macOS)
        // App ▸ Settings…, ⌘, — the Mac's own place for it. A gear in the
        // sidebar pushed Settings into the detail pane in place of whatever
        // tracker was open.
        Settings {
            MacSettingsView()
                .preferredColorScheme(Appearance.stored(appearanceRaw).colorScheme)
                // The Apple Intelligence switches read each advisor's
                // availability, so a stub run's Settings window needs the
                // stubs too, or it describes the real model instead.
                .modifier(TripsIntelligenceSetting())
                #if DEBUG
                .modifier(TripAdvisorStub())
                #endif
                .modifier(FinanceAppEnvironment())
                .modifier(MealsAppEnvironment())
        }
        .providingStores(of: self)

        // A month's report in a window of its own — opened from Finance with
        // `openWindow(id: "finance-report", value:)` (the toolbar's Report
        // button, a month's View Report, Year in Review). The value is the
        // scope and whose figures, so a second month opens a second window
        // and the same one brings its window forward.
        WindowGroup("Report", id: FinanceTrackerModule.reportWindowID, for: FinanceReportWindowValue.self) { $value in
            FinanceTrackerModule.reportWindow(
                value: $value,
                context: financeContainer.viewContext,
                container: financeContainer
            )
            .preferredColorScheme(Appearance.stored(appearanceRaw).colorScheme)
            // What the main window's split view gives a module's screens (see
            // HomeView's macBody): a window of its own is outside that split
            // view, so without these the report read the phone layout, the
            // Mac's two-column forms and Trips' `managedObjectContext` — the
            // context a Finance month once crashed fetching from.
            .environment(\.moduleLayout, .sidebar)
            .environment(\.managedObjectContext, financeContainer.viewContext)
            .formStyle(.grouped)
            .presentsShareSheetsWithoutOutcome()
            .modifier(FinanceAppEnvironment())
            .frame(minWidth: 760, minHeight: 520)
        }
        .providingStores(of: self)
        .defaultSize(width: 1180, height: 820)
        // Not brought back at the next launch: a report window restored on
        // its own could come back without the main window (saved window
        // state already kept the schema run's window from opening — see
        // scripts/cloudkit/init-schema.sh), and a report is cheap to open
        // again from its month.
        .restorationBehavior(.disabled)
        #endif
    }
}

private extension Scene {
    /// Every store and the sync monitor, for a scene's views. The main window
    /// and the Mac's Settings window both need them: Settings counts each
    /// tracker's records, and would read empty stores without them.
    func providingStores(of app: BhavikApp) -> some Scene {
        modelContainer(app.container)
            // Threads Trips' Core Data context to HomeView (its own @FetchRequest,
            // and what it passes on explicitly to TripTrackerModule.rootView(context:))
            // and to the module itself once opened, the same way .modelContainer
            // above threads the SwiftData context to every other module's @Query.
            .environment(\.managedObjectContext, app.tripContainer.viewContext)
            // The container itself (not just its context) — Trips' Share button
            // and its sharing-status badges need it to call `presentShareSheet`
            // and `SharingStatusResolver`. See Core's `ModulePersistentContainers.swift`.
            .environment(\.tripPersistentContainer, app.tripContainer)
            // Fuel's own key — see `fuelContainer`'s doc comment above for why
            // this isn't also `\.managedObjectContext`.
            .environment(\.fuelManagedObjectContext, app.fuelContainer.viewContext)
            // The container itself (not just its context) — Fuel's Share button
            // and its sharing-status badges need it to call `presentShareSheet`
            // and `SharingStatusResolver`. See Core's `ModulePersistentContainers.swift`.
            .environment(\.fuelPersistentContainer, app.fuelContainer)
            // Explore's own key — same reasoning as Fuel's.
            .environment(\.exploreManagedObjectContext, app.exploreContainer.viewContext)
            // The container itself (not just its context) — Explore's Share
            // button and its sharing-status badges need it to call
            // `presentShareSheet` and `SharingStatusResolver`. See Core's
            // `ModulePersistentContainers.swift`.
            .environment(\.explorePersistentContainer, app.exploreContainer)
            // Finance's own key — same reasoning as Fuel's.
            .environment(\.financeManagedObjectContext, app.financeContainer.viewContext)
            // The container itself (not just its context) — Finance's Share
            // button and its sharing-status badges need it, same as Explore's above.
            .environment(\.financePersistentContainer, app.financeContainer)
            // TV's watch lists — same reasoning as Finance's two keys above.
            .environment(\.tvListManagedObjectContext, app.tvListContainer.viewContext)
            .environment(\.tvListPersistentContainer, app.tvListContainer)
            // Recipes' own key — same reasoning as Fuel's.
            .environment(\.recipesManagedObjectContext, app.recipesContainer.viewContext)
            // The container itself (not just its context) — Share with Partner
            // and the "Shared" badge need it, same as Finance's above.
            .environment(\.recipesPersistentContainer, app.recipesContainer)
            // The saved recipes a meal idea can link to: Meals can't import
            // Recipes, so it reads them through Core's `RecipeCatalogue`.
            .environment(\.recipeCatalogue, app.recipeCatalogue)
            // To-Do's own key — same reasoning as Fuel's.
            .environment(\.todoManagedObjectContext, app.todoContainer.viewContext)
            // The container itself (not just its context) — To-Do's Share
            // button and its "Shared" badge need it, same as Finance's above.
            .environment(\.todoPersistentContainer, app.todoContainer)
            // Meals' two keys — same reasoning as To-Do's.
            .environment(\.mealsManagedObjectContext, app.mealsContainer.viewContext)
            .environment(\.mealsPersistentContainer, app.mealsContainer)
            // Fantasy's two keys — same reasoning as To-Do's.
            .environment(\.fantasyManagedObjectContext, app.fantasyContainer.viewContext)
            .environment(\.fantasyPersistentContainer, app.fantasyContainer)
            .environment(app.syncMonitor)
    }
}

#if os(macOS)
/// The Trackers menu: ⌘0 is the Overview, and ⌘1 onward jumps straight to a
/// tracker, numbered in the sidebar's own order and skipping hidden ones, so
/// ⌘1 is always the top row. There are nine such keys; trackers past the ninth
/// are listed without one.
/// A Scene's `.commands` sits outside the WindowGroup's view hierarchy, so it
/// can't reach into HomeView's own `@State` — the key window's HomeView hands
/// its selection over as a focused scene value (`FocusedValues.trackerSelection`)
/// instead. It used to post a notification, which every open window obeyed.
private struct TrackerCommands: Commands {
    @ObservedObject private var layoutStore = TrackerLayoutStore.shared
    /// nil with no window open; `.some(nil)` is the Overview.
    @FocusedBinding(\.trackerSelection) private var selection: SelectedModule??

    var body: some Commands {
        CommandMenu("Trackers") {
            Button("Overview") {
                selection = .some(nil)
            }
            .keyboardShortcut("0", modifiers: .command)
            .disabled(selection == nil)
            Divider()
            // Every visible tracker, but keys for the first nine only: ⌘0 is
            // the Overview's, and "10" isn't one keystroke — `Character("10")`
            // traps. A tenth is still listed, without a shortcut.
            ForEach(Array(layoutStore.visibleModules.enumerated()), id: \.element) { index, module in
                Button(module.accent.name) {
                    selection = .some(module)
                }
                .keyboardShortcut(shortcut(at: index))
                .disabled(selection == nil)
            }
        }
    }

    /// ⌘1 to ⌘9 for the first nine rows, nothing after them.
    private func shortcut(at index: Int) -> KeyboardShortcut? {
        guard index < 9 else { return nil }
        return KeyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .command)
    }
}

/// View ▸ Refresh from iCloud, ⌘R. Unlike the Trackers menu this needs no
/// notification: the monitor is the app's own object, not HomeView state.
private struct CloudSyncCommands: Commands {
    let monitor: CloudSyncMonitor

    var body: some Commands {
        CommandGroup(after: .toolbar) {
            Button("Refresh from iCloud") {
                Task { await monitor.refresh() }
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(monitor.isRefreshing)
        }
    }
}
#endif

#if DEBUG
/// `-CloudSyncRefreshAfter <seconds>` runs an app-wide refresh that long after
/// launch and prints how it ended — the only way to watch whether a refresh
/// really makes mirroring import, alongside `-com.apple.CoreData.CloudKitDebug 1`
/// and the "CloudSync" log category.
private enum CloudSyncRefreshProbe {
    @MainActor
    static func scheduleIfRequested(_ monitor: CloudSyncMonitor) {
        let delay = UserDefaults.standard.double(forKey: "CloudSyncRefreshAfter")
        guard delay > 0 else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay))
            print("CloudSyncRefreshProbe: refreshing at \(Date.now)")
            let outcome = await monitor.refresh()
            print("CloudSyncRefreshProbe: \(outcome) at \(Date.now)")
        }
    }
}

/// `-WeatherStub YES` swaps in made-up weather for the whole app.
///
/// The live WeatherKit provider throws until the WeatherKit capability is
/// enabled for the app ID and the entitlement is added, and Trips and Explore
/// then quietly show no weather at all — so without this there is no way to
/// see a day strip or a weather card on a simulator. Set at the root so it
/// reaches the modules' full-screen covers too.
private struct WeatherStub: ViewModifier {
    func body(content: Content) -> some View {
        if UserDefaults.standard.bool(forKey: "WeatherStub") {
            content.environment(\.weatherProvider, StubWeatherProvider())
        } else {
            content
        }
    }
}

/// `-TripAdvisorStub YES` swaps in a made-up plan reviewer and made-up places
/// for the whole app, the way `-WeatherStub YES` swaps weather: the same
/// answers every run, at once, offline, and on hardware with no Apple
/// Intelligence. Set at the root so it reaches Trips' full-screen cover.
private struct TripAdvisorStub: ViewModifier {
    func body(content: Content) -> some View {
        if UserDefaults.standard.bool(forKey: "TripAdvisorStub") {
            content
                .environment(\.tripAdvisor, StubTripAdvisor(delay: .milliseconds(250)))
                .environment(\.placeSearcher, StubPlaceSearcher())
        } else {
            content
        }
    }
}

/// `-TripAdvisorProbe YES`: runs the Trips engine — plan check, the brief,
/// a streamed review and a "Suggest Places" run — against the real on-device
/// model and Apple Maps (or the stubs, with `-TripAdvisorStub YES` too) on a
/// made-up trip in the in-memory store, printing each line as it comes.
/// `-TripAdvisorProbeQuit YES` quits when it's done.
///
/// Started from `init`, not a view's `.task`: the first try hung off the
/// window's content, and on a Mac with a saved window from a normal launch,
/// state restoration found no window of the probe's type, opened none, and
/// the probe never ran.
/// `-InMemoryStores YES`: the whole app on empty in-memory stores, with no
/// CloudKit — add a seeder (`-FinanceSeed YES`, …) to fill it. It's how to
/// look at the Mac app from a build that can't be signed for iCloud: an
/// unsigned build, signed ad hoc, run directly. Before this flag, the only
/// in-memory launches were the schema run and `-TripAdvisorProbe`, which
/// both replace the UI, so checking the Mac month-entry grid took a
/// temporary patch to BhavikApp.
#if DEBUG
enum InMemoryStoresLaunch {
    static var isRequested: Bool { UserDefaults.standard.bool(forKey: "InMemoryStores") }
}
#endif

private enum TripAdvisorProbeRunner {
    @MainActor
    static func start(context: NSManagedObjectContext) {
        let stubbed = UserDefaults.standard.bool(forKey: "TripAdvisorStub")
        let advisor: any TripAdvising = stubbed ? StubTripAdvisor() : TripAdvisors.makeDefault()
        let searcher: any PlaceSearching = stubbed ? StubPlaceSearcher() : MapKitPlaceSearcher()
        let model: String
        if #available(iOS 26.0, macOS 26.0, *) {
            model = FoundationModelsTripAdvisor.modelDescription
        } else {
            model = "no Foundation Models on this system"
        }
        Task { @MainActor in
            _ = await TripAdvisorProbe.run(context: context, advisor: advisor, searcher: searcher, modelDescription: model) { line in
                print(line)
                fflush(stdout)
            }
            print("TripAdvisorProbe: done")
            fflush(stdout)
            if UserDefaults.standard.bool(forKey: "TripAdvisorProbeQuit") { exit(0) }
        }
    }
}
#endif
