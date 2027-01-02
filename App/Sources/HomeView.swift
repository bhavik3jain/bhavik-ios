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

struct HomeView: View {
    @State private var selectedModule: SelectedModule?
    /// Which trackers the hub and the Mac sidebar list, in what order — set
    /// from Settings' Customize Trackers screen.
    @ObservedObject private var layoutStore = TrackerLayoutStore.shared
    @ObservedObject private var notificationRouter = SharedChangeNotificationRouter.shared

    // Each module's own data, so a row can say what is actually going on
    // rather than repeating a fixed description.
    @Query(filter: #Predicate<WorkoutSession> { $0.finishedAt != nil }, sort: \WorkoutSession.startedAt, order: .reverse)
    private var sessions: [WorkoutSession]
    @Query private var shows: [Show]
    // The unwatched episodes, in one fetch, for the TV figures below (hub
    // row, peek, sidebar, Overview card). Reached through `show.episodes`
    // instead, each episode was a fault that cost a SQLite round trip of its
    // own the first time anything read it — several thousand of them, on the
    // main thread, every launch. See `Schedule`.
    @Query(filter: Schedule.unwatched) private var episodes: [Episode]
    @Query(filter: #Predicate<Parcel> { !$0.isArchived }) private var parcels: [Parcel]
    // Trips moved to Core Data — see BhavikApp.init()'s tripContainer, which
    // sets this environment key at the WindowGroup level the same way
    // .modelContainer(container) does for every @Query above. Read here both
    // for this view's own summary (below) and to pass on explicitly to
    // TripTrackerModule.rootView(context:) in moduleContent(for:) — a module
    // is handed its context explicitly rather than relying on it having been
    // set globally, since a second Core Data module (Fuel, Explore) will need
    // a context of its own that can't share this one environment key.
    @Environment(\.managedObjectContext) private var tripContext
    // The container itself, for Trips' Share button and sharing-status badges
    // — see Core's `ModulePersistentContainers.swift`.
    @Environment(\.tripPersistentContainer) private var tripPersistentContainer
    // Phase (under way, upcoming, finished) is worked out from the dates in
    // Swift; only the stored archive flag can go in the predicate.
    @FetchRequest(sortDescriptors: [], predicate: NSPredicate(format: "isArchived == NO"))
    private var tripResults: FetchedResults<SharedTrip>
    private var trips: [SharedTrip] { Array(tripResults) }
    // Fuel moved to Core Data too — see BhavikApp.init()'s fuelContainer.
    // Reads Core's own `\.fuelManagedObjectContext` key rather than
    // `\.managedObjectContext`, which Trips already occupies at this level —
    // see ModuleManagedObjectContexts.swift's doc comment. And unlike Trips'
    // `tripResults` above, this can't be a plain `@FetchRequest` either: that
    // property wrapper only ever reads `\.managedObjectContext`, which on
    // this same view already resolves to Trips' container, so a second
    // `@FetchRequest` declared here would silently query the wrong store.
    // `ManagedObjectFetch` fetches directly against the context it's handed
    // instead — see its own doc comment.
    @Environment(\.fuelManagedObjectContext) private var fuelContext
    // The container itself, for Fuel's Share button and sharing-status badges
    // — same reasoning as `tripPersistentContainer` above.
    @Environment(\.fuelPersistentContainer) private var fuelPersistentContainer
    @StateObject private var vehicleFetch = ManagedObjectFetch<SharedVehicle>(
        SharedVehicle.fetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \SharedVehicle.createdAt, ascending: true)])
    )
    private var vehicles: [SharedVehicle] { vehicleFetch.results }
    // Explore moved to Core Data too — see BhavikApp.init()'s exploreContainer
    // and its own `\.exploreManagedObjectContext` key, the same reasoning as
    // Fuel's `fuelContext`/`vehicleFetch` above.
    @Environment(\.exploreManagedObjectContext) private var exploreContext
    // The container itself, for Explore's Share button and sharing-status
    // badges — same reasoning as `fuelPersistentContainer` above.
    @Environment(\.explorePersistentContainer) private var explorePersistentContainer
    @StateObject private var guideFetch = ManagedObjectFetch<SharedGuide>(
        SharedGuide.fetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \SharedGuide.createdAt, ascending: false)])
    )
    private var guides: [SharedGuide] { guideFetch.results }
    // Finance is Core Data too — see BhavikApp.init()'s financeContainer and
    // its own `\.financeManagedObjectContext` key, the same reasoning as
    // Explore's `exploreContext`/`guideFetch` above. Every household's
    // months come back; the peek and detail keep the household the module
    // shows (which is why they take the container) and pick its newest.
    @Environment(\.financeManagedObjectContext) private var financeContext
    // The container itself, for Finance's Share button and sharing-status
    // badges — same reasoning as `fuelPersistentContainer` above.
    @Environment(\.financePersistentContainer) private var financePersistentContainer
    @Environment(CloudSyncMonitor.self) private var syncMonitor: CloudSyncMonitor?
    @StateObject private var financeMonthFetch = ManagedObjectFetch<SharedFinanceMonth>(
        SharedFinanceMonth.fetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \SharedFinanceMonth.yearMonth, ascending: true)])
    )
    private var financeMonths: [SharedFinanceMonth] { financeMonthFetch.results }
    // TV's watch lists are Core Data too — see BhavikApp.init()'s
    // tvListContainer. Only handed on to TV, which reads its own lists.
    @Environment(\.tvListManagedObjectContext) private var tvListContext
    @Environment(\.tvListPersistentContainer) private var tvListPersistentContainer
    // Recipes is Core Data too — see BhavikApp.init()'s recipesContainer and
    // its own `\.recipesManagedObjectContext` key, the same reasoning as
    // Explore's `exploreContext`/`guideFetch` above.
    @Environment(\.recipesManagedObjectContext) private var recipesContext
    // The container itself, for Recipes' Share with Partner and its "Shared"
    // badge — same reasoning as `fuelPersistentContainer` above.
    @Environment(\.recipesPersistentContainer) private var recipesPersistentContainer
    @StateObject private var recipeFetch = ManagedObjectFetch<SharedRecipe>(
        SharedRecipe.fetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \SharedRecipe.createdAt, ascending: false)])
    )
    private var recipes: [SharedRecipe] { recipeFetch.results }
    // To-Do is Core Data too — see BhavikApp.init()'s todoContainer and its
    // own `\.todoManagedObjectContext` key, the same reasoning as Explore's
    // `exploreContext`/`guideFetch` above. Every to-do comes back; the
    // module picks out today's and the overdue ones.
    @Environment(\.todoManagedObjectContext) private var todoContext
    // The container itself, for To-Do's Share button and its "Shared" badge —
    // same reasoning as `fuelPersistentContainer` above.
    @Environment(\.todoPersistentContainer) private var todoPersistentContainer
    @StateObject private var todoFetch = ManagedObjectFetch<SharedTodoItem>(
        SharedTodoItem.fetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \SharedTodoItem.createdAt, ascending: true)])
    )
    private var todos: [SharedTodoItem] { todoFetch.results }
    // Meals is Core Data too — see BhavikApp.init()'s mealsContainer and its
    // own `\.mealsManagedObjectContext` key, the same reasoning as Explore's.
    @Environment(\.mealsManagedObjectContext) private var mealsContext
    @Environment(\.mealsPersistentContainer) private var mealsPersistentContainer
    @StateObject private var mealFetch = ManagedObjectFetch<SharedMealEntry>(
        SharedMealEntry.fetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \SharedMealEntry.dayKey, ascending: false)])
    )
    private var meals: [SharedMealEntry] { mealFetch.results }
    // Fantasy is Core Data too — see BhavikApp.init()'s fantasyContainer and
    // its own `\.fantasyManagedObjectContext` key, the same reasoning again.
    @Environment(\.fantasyManagedObjectContext) private var fantasyContext
    @Environment(\.fantasyPersistentContainer) private var fantasyPersistentContainer
    @StateObject private var fantasySeasonFetch = ManagedObjectFetch<SharedFantasySeason>(
        SharedFantasySeason.fetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \SharedFantasySeason.year, ascending: false)])
    )
    private var fantasySeasons: [SharedFantasySeason] { fantasySeasonFetch.results }
    /// What the phone's tiles and peeks take as now. Left to whenever home was
    /// last drawn, an app kept open
    /// overnight still said "3 today" of yesterday's.
    @State private var hubNow = Date.now
    @Environment(\.scenePhase) private var hubScenePhase
    /// Written by a Fuel peek's "Open My X3" so the module opens on that car.
    @AppStorage(FuelTrackerModule.selectedVehicleDefaultsKey) private var selectedVehicleName = ""
    /// The Finance peek's Add Transaction: the editor over the hub, without
    /// opening the module.
    @State private var isAddingFinanceTransaction = false

    #if os(macOS)
    /// The section each tracker was last left on in the Mac sidebar, so coming
    /// back to Fuel lands on Trends again — what a tab bar's own selection did.
    @State private var macSections: [SelectedModule: String] = [:]
    /// The trip open in Trips; nil shows the trip list. Kept here, not in the
    /// module, so the Overview's trip card can open a trip on a given face.
    @State private var openTripID: NSManagedObjectID?
    @State private var tripSection: TripSection = .plan
    #endif

    #if os(iOS)
    /// Home's four tiles, set from Edit Home.
    @ObservedObject private var homeLayoutStore = HomeLayoutStore.shared
    /// More or Edit Home, over home.
    @State private var homePage: HomePage?
    /// The editor home's + or a tile's button opened.
    @State private var homeAdd: HomeAdd?
    /// A tracker to open once what's over home has closed.
    @State private var waitingModule: SelectedModule?
    @Environment(\.modelContext) private var modelContext
    @FetchRequest(sortDescriptors: []) private var tripWishes: FetchedResults<SharedTripWish>
    /// One is enough to know there are some.
    @Query(Self.anyArchivedParcel) private var archivedParcels: [Parcel]

    private static var anyArchivedParcel: FetchDescriptor<Parcel> {
        var descriptor = FetchDescriptor<Parcel>(predicate: #Predicate { $0.isArchived })
        descriptor.fetchLimit = 1
        return descriptor
    }
    #endif

    var body: some View {
        Group {
            #if os(macOS)
            macBody
            #else
            iOSBody
            #endif
        }
        // Starts (or restarts, if the environment value ever changes) the
        // Fuel fetch — see `vehicleFetch`'s own doc comment for why this
        // can't just be a `@FetchRequest` alongside `tripResults` above.
        .task(id: fuelContext) {
            guard let fuelContext else { return }
            vehicleFetch.start(context: fuelContext)
        }
        // Starts (or restarts) the Explore fetch, same reasoning as the Fuel
        // one just above.
        .task(id: exploreContext) {
            guard let exploreContext else { return }
            guideFetch.start(context: exploreContext)
        }
        // Starts (or restarts) the Finance fetch, same reasoning again.
        .task(id: financeContext) {
            guard let financeContext else { return }
            financeMonthFetch.start(context: financeContext)
        }
        // Starts (or restarts) the Recipes fetch, same reasoning again.
        .task(id: recipesContext) {
            guard let recipesContext else { return }
            recipeFetch.start(context: recipesContext)
        }
        // Starts (or restarts) the To-Do fetch, same reasoning again.
        .task(id: todoContext) {
            guard let todoContext else { return }
            todoFetch.start(context: todoContext)
        }
        // Starts (or restarts) the Meals and Fantasy fetches, same reasoning.
        .task(id: mealsContext) {
            guard let mealsContext else { return }
            mealFetch.start(context: mealsContext)
        }
        .task(id: fantasyContext) {
            guard let fantasyContext else { return }
            fantasySeasonFetch.start(context: fantasyContext)
        }
        .showsShareAcceptOutcome()
        .sheet(isPresented: $isAddingFinanceTransaction) {
            #if os(iOS)
            openWaitingModule()
            #endif
        } content: {
            if let financeContext, let financePersistentContainer {
                FinanceTrackerModule.addTransactionView(context: financeContext, container: financePersistentContainer)
            }
        }
        // A tapped shared-change notification opens its tracker: the same
        // selection the hub row, the Mac sidebar and ⌘1… set. `initial`, so
        // a tap that launched the app is picked up once the hub exists.
        .onChange(of: notificationRouter.moduleToOpen, initial: true) { _, raw in
            guard let raw, let module = SelectedModule(rawValue: RetiredTracker.current(raw)) else { return }
            notificationRouter.moduleToOpen = nil
            #if os(macOS)
            selectedModule = module
            #else
            show(module)
            #endif
        }
        // What's on screen, so a notification about it is held back while
        // the app is in front — see SharedChangeNotificationDelegate.
        .onChange(of: selectedModule, initial: true) { _, module in
            notificationRouter.foregroundModuleID = module?.rawValue
        }
        #if os(iOS)
        // A tap on a tracker in the Home Screen widget. The same way in as a
        // tapped notification.
        .onOpenURL { url in
            guard let id = TrackerLink.trackerID(url) else { return }
            // Card perks have a widget of their own, and live in Finance.
            if id == CardPerksRouter.trackerID { CardPerksRouter.shared.isPending = true }
            notificationRouter.moduleToOpen = id == CardPerksRouter.trackerID ? SelectedModule.finance.rawValue : id
        }
        // Only on the way out. A launch passes through `.inactive` too, before
        // anything has been fetched, and would write eleven empty trackers.
        .onChange(of: hubScenePhase) { old, _ in
            if old == .active { HomeWidgetSnapshot.save(detail: widgetDetail) }
        }
        #endif
    }

    // MARK: - iOS: home's tiles, modules as a full-screen cover

    #if os(iOS)
    private var iOSBody: some View {
        // The order the trackers are in everywhere but the tiles themselves.
        let visible = HomeLayout.ordered(layoutStore.layout, known: SelectedModule.allCases.map(\.rawValue))
        let tiles = homeLayoutStore.layout.tiles(visible: visible).compactMap(SelectedModule.init(rawValue:))
        let others = homeLayoutStore.layout.others(visible: visible).compactMap(SelectedModule.init(rawValue:))
        return PhoneHome(
            tiles: tiles,
            others: others,
            now: hubNow,
            tile: { homeTile(for: $0) },
            perform: perform,
            openPage: { homePage = $0 },
            peek: peek,
            menu: tileMenu
        )
        // Every store at once, not `.refreshesFromCloud()`: this screen's
        // `\.managedObjectContext` is Trips' alone, and the tiles come from
        // every tracker.
        .refreshable { await syncMonitor?.refresh() }
        .fullScreenCover(item: $selectedModule) { module in
            moduleContent(for: module)
                .presentsShareSheets()
                // A tapped notification's list of changes, over the
                // tracker it opened — see SharedChangeDigest.
                .showsSharedChangeDigest(moduleID: module.rawValue, tint: Look.blue)
        }
        .sheet(item: $homePage, onDismiss: openWaitingModule) { page in
            switch page {
            case .more:
                MoreView(others: others, fact: { homeTile(for: $0).fact }, open: show) { homePage = .edit }
            case .edit:
                EditHomeView(
                    tiles: tiles,
                    visible: visible.compactMap(SelectedModule.init(rawValue:)),
                    hidesSome: !layoutStore.layout.hidden.isEmpty,
                    save: { homeLayoutStore.save(homeLayoutStore.layout.adopting($0, visible: visible)) }
                )
            }
        }
        .sheet(item: $homeAdd, onDismiss: openWaitingModule) { addView(for: $0).tint(Look.blue) }
        // Not promised on the main thread.
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)) { _ in
            hubNow = Self.homeTime
        }
        .onChange(of: hubScenePhase) { _, phase in
            if phase == .active { hubNow = Self.homeTime }
        }
        .onChange(of: selectedModule) { _, module in
            if module == nil { hubNow = Self.homeTime }
        }
        // The tiles say when: a meal passes, a prep step falls due.
        .task {
            while (try? await Task.sleep(for: .seconds(60))) != nil {
                if hubScenePhase == .active, selectedModule == nil { hubNow = Self.homeTime }
            }
        }
        .onAppear { hubNow = Self.homeTime }
        #if DEBUG
        .task { await seedForHome() }
        #endif
    }

    /// Now, or with `-HomeDaysAhead 45` in a debug build that many days on:
    /// the way to see what home says once nothing is coming up.
    private static var homeTime: Date {
        #if DEBUG
        .now.addingTimeInterval(Double(UserDefaults.standard.integer(forKey: "HomeDaysAhead")) * 86_400)
        #else
        .now
        #endif
    }

    #if DEBUG
    /// Runs the seeds the launch asked for, on in-memory stores, or with
    /// `-HomeSeed YES` on the real ones too, where what's tried out is kept.
    /// They wait for their tracker to be opened otherwise, and home had nothing
    /// to show until every one of them had been.
    private func seedForHome() async {
        guard InMemoryStoresLaunch.isRequested || UserDefaults.standard.bool(forKey: "HomeSeed") else { return }
        if GymDebugSeed.isRequested {
            ExerciseSeed.seedIfNeeded(context: modelContext)
            GymDebugSeed.run(context: modelContext)
        }
        if ParcelDebugSeed.isRequested { ParcelDebugSeed.run(context: modelContext) }
        // Not `isRequested` for these three, which a simulator that has ever
        // opened them on a real store answers no for good; these are empty.
        if UserDefaults.standard.bool(forKey: "TripSeed") { TripDebugSeed.run(context: tripContext) }
        if let fuelContext, UserDefaults.standard.bool(forKey: "FuelSeedCSV") { FuelDebugSeed.run(context: fuelContext) }
        if let exploreContext, UserDefaults.standard.bool(forKey: "ExploreSeed") { ExploreDebugSeed.run(context: exploreContext) }
        if let financeContext, FinanceDebugSeed.isRequested { FinanceDebugSeed.run(context: financeContext, container: financePersistentContainer) }
        if let recipesContext, RecipeDebugSeed.isRequested { RecipeDebugSeed.run(context: recipesContext, container: recipesPersistentContainer) }
        if let todoContext, TodoDebugSeed.isRequested { TodoDebugSeed.run(context: todoContext, container: todoPersistentContainer) }
        if let mealsContext, MealDebugSeed.isRequested { MealDebugSeed.run(context: mealsContext, container: mealsPersistentContainer) }
        if let fantasyContext, FantasyDebugSeed.isRequested { FantasyDebugSeed.run(context: fantasyContext, container: fantasyPersistentContainer) }
        // No key: the made-up show, offline.
        if TVTracker.DebugSeed.isRequested { await TVTracker.DebugSeed.run(context: modelContext, apiKey: "") }
        // `-HomeOpen meals`, `-HomeAdd fuel` (a tracker, or its editor) and
        // `-HomePage more` or `edit`: reached with no tap to send.
        let arguments = UserDefaults.standard
        if let page = arguments.string(forKey: "HomePage").flatMap(HomePage.init) { homePage = page }
        if let module = arguments.string(forKey: "HomeOpen").flatMap(SelectedModule.init) { perform(module, .open) }
        if let module = arguments.string(forKey: "HomeAdd").flatMap(SelectedModule.init) { perform(module, .add()) }
    }
    #endif

    /// Opens a tracker, over whatever home has open. A cover can't come up
    /// while a sheet is there: More is closed first, and an editor with
    /// something typed in it is left until it's done with.
    private func show(_ module: SelectedModule) {
        guard homePage != nil || homeAdd != nil || isAddingFinanceTransaction else {
            selectedModule = module
            return
        }
        waitingModule = module
        homePage = nil
    }

    private func openWaitingModule() {
        guard homePage == nil, homeAdd == nil, !isAddingFinanceTransaction, let module = waitingModule else { return }
        waitingModule = nil
        selectedModule = module
    }

    /// A tile's long-press menu: the tracker's own, and for Finance what its
    /// tile shows.
    @ViewBuilder
    private func tileMenu(for module: SelectedModule) -> some View {
        contextMenuItems(for: module)
        if module == .finance {
            Menu("Tile Shows", systemImage: "rectangle.on.rectangle") {
                FinanceTilePicker(store: homeLayoutStore)
            }
        }
    }

    private func homeTile(for module: SelectedModule) -> HomeTile {
        switch module {
        case .trips: TripTrackerModule.homeTile(trips: trips, wishes: Array(tripWishes), asOf: hubNow)
        case .explore: ExploreTrackerModule.homeTile(guides: guides)
        case .gym: GymTrackerModule.homeTile(sessions: sessions, asOf: hubNow)
        case .tv: TVTrackerModule.homeTile(shows: shows, unwatched: episodes, asOf: hubNow)
        case .parcels: ParcelTrackerModule.homeTile(parcels: parcels, hasArchived: !archivedParcels.isEmpty, asOf: hubNow)
        case .fuel: FuelTrackerModule.homeTile(vehicles: vehicles, asOf: hubNow)
        case .finance: FinanceTrackerModule.homeTile(homeLayoutStore.financeStyle, months: financeMonths, container: financePersistentContainer, asOf: hubNow)
        case .recipes: RecipeTrackerModule.homeTile(recipes: recipes, asOf: hubNow)
        case .todo: TodoTrackerModule.homeTile(items: todos, asOf: hubNow)
        case .meals: MealTrackerModule.homeTile(entries: meals, container: mealsPersistentContainer!, asOf: hubNow)
        case .fantasy: FantasyTrackerModule.homeTile(seasons: fantasySeasons, asOf: hubNow)
        }
    }

    private func isTile(_ module: SelectedModule) -> Bool {
        let visible = HomeLayout.ordered(layoutStore.layout, known: SelectedModule.allCases.map(\.rawValue))
        return homeLayoutStore.layout.tiles(visible: visible).contains(module.rawValue)
    }

    private func perform(_ module: SelectedModule, _ action: HomeTile.Action) {
        switch action {
        case .open:
            // Its tile is about perks, so that's what it opens.
            if module == .finance, homeLayoutStore.financeStyle == .perks, isTile(module) {
                CardPerksRouter.shared.isPending = true
            }
            show(module)
        case .tick(let id):
            switch module {
            case .todo: TodoTrackerModule.tick(id, in: todos, context: todoContext!, container: todoPersistentContainer!)
            case .finance: FinanceTrackerModule.usePerk(id, context: financeContext!, container: financePersistentContainer!)
            case .tv: TVTrackerModule.tick(id, in: episodes, context: modelContext)
            default: break
            }
        case .add(let what):
            // Nowhere of theirs to add to: the tracker says why.
            let canAdd = switch module {
            case .finance where what == FinanceTrackerModule.addsBudget:
                FinanceTrackerModule.canAddBudget(months: financeMonths, container: financePersistentContainer!)
            case .finance: FinanceTrackerModule.canAddTransaction(context: financeContext, container: financePersistentContainer)
            case .todo: TodoTrackerModule.canAdd(context: todoContext!, container: todoPersistentContainer!)
            case .fantasy: FantasyTrackerModule.canAdd(context: fantasyContext!, container: fantasyPersistentContainer!)
            default: true
            }
            if canAdd { homeAdd = HomeAdd(module: module, what: what) } else { show(module) }
        }
    }

    /// A tracker's editor on its own, over home. Each is handed its tracker's
    /// store, as `moduleContent(for:)` does: this level's own is Trips'.
    @ViewBuilder
    private func addView(for add: HomeAdd) -> some View {
        switch add.module {
        case .trips: TripTrackerModule.addView(context: tripContext, container: tripPersistentContainer!)
        case .explore: ExploreTrackerModule.addView(context: exploreContext!, container: explorePersistentContainer!)
        case .gym: GymTrackerModule.addView()
        case .tv: TVTrackerModule.addView()
        case .parcels: ParcelTrackerModule.addView()
        case .fuel: FuelTrackerModule.addView(add.what, vehicles: vehicles, context: fuelContext!, container: fuelPersistentContainer!)
        case .finance:
            if add.what == FinanceTrackerModule.addsBudget {
                FinanceTrackerModule.addBudgetView(months: financeMonths, context: financeContext!, container: financePersistentContainer!)
            } else {
                FinanceTrackerModule.addTransactionView(context: financeContext!, container: financePersistentContainer!)
            }
        case .recipes: RecipeTrackerModule.addView(context: recipesContext!, container: recipesPersistentContainer!)
        case .todo: TodoTrackerModule.addView(context: todoContext!, container: todoPersistentContainer!)
        case .meals: MealTrackerModule.addView(context: mealsContext!, container: mealsPersistentContainer!)
        case .fantasy:
            FantasyTrackerModule.addView(seasons: fantasySeasons, context: fantasyContext!, container: fantasyPersistentContainer!)
        }
    }
    #endif

    // MARK: - macOS: a sidebar, modules in the detail pane

    #if os(macOS)
    /// Replaces the hub-and-sheet pattern with the split view a Mac app is
    /// expected to have: the sidebar IS the way in and out of a tracker, so
    /// there is no dismiss control to build and no sheet to size.
    ///
    /// The sidebar lists the trackers and nothing else; a tracker's sections
    /// are a segmented control in the window's toolbar (`ModuleTabView`'s
    /// `.sidebar` layout), and Trips' trips are a list inside Trips. Both used
    /// to be rows nested under the open tracker, so the sidebar grew and shrank
    /// with every click and read as two levels of navigation in one list.
    private var macBody: some View {
        NavigationSplitView {
            // Re-read once a minute, as the sync footer is: "Day 3" and "in 12
            // days" were read from `.now` only when a query changed, so a
            // window left open overnight still said yesterday's.
            TimelineView(.everyMinute) { context in
                List(selection: sidebarSelection) {
                    Label("Overview", systemImage: "square.grid.2x2")
                        .tag(MacSidebarItem.overview)

                    Section("Trackers") {
                        ForEach(layoutStore.visibleModules) { module in
                            MacSidebarRow(accent: module.accent, icon: module.icon, detail: sidebarDetail(for: module, asOf: context.date))
                                .tag(MacSidebarItem.tracker(module))
                                .badge(module == .finance ? CardPerkReminders.shared.dueCount : 0)
                                .contextMenu { contextMenuItems(for: module) }
                        }
                    }
                }
            }
            // ⌘R had nothing on screen to show it working unless Settings
            // happened to be open; the sidebar is always there.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let syncMonitor { MacSyncFooter(monitor: syncMonitor) }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 280)
        } detail: {
            if let selectedModule {
                moduleContent(
                    for: selectedModule,
                    section: sectionBinding(for: selectedModule),
                    trip: openTripBinding,
                    tripSection: $tripSection
                )
                .environment(\.moduleLayout, .sidebar)
                .showsSharedChangeDigest(moduleID: selectedModule.rawValue, tint: selectedModule.accent.color)
                // Every form — editors, sheets, settings panes — in the grouped
                // style System Settings uses, not the Mac's default two-column
                // one, which laid the phone's forms out like a 2001 dialog.
                .formStyle(.grouped)
                // A fresh identity per tracker, so switching trackers can't
                // leave one module's navigation state bleeding into another's
                // view — the same freshness a fullScreenCover's own dismissal
                // and re-presentation gives it on iOS. Per tracker, not per
                // section: a module keeps its own state (Fuel's add sheet)
                // across its sections, as it does across its tabs.
                .id(selectedModule)
            } else {
                MacOverview(
                    modules: layoutStore.visibleModules,
                    syncMonitor: syncMonitor,
                    open: { selectedModule = $0 },
                    isTall: overviewCardIsTall
                ) { module, now in
                    overviewCard(for: module, asOf: now)
                }
            }
        }
        // Again on the split view itself: a screen a module pushes (an
        // account, a month, a guide) is hosted by the split view's own
        // navigation, not under the detail column's modifiers or the module's
        // own root. It read the phone layout, the Mac's default form style
        // and Trips' context, which Finance's month screen crashed fetching
        // from (NSInvalidArgumentException in a @FetchRequest).
        .environment(\.moduleLayout, .sidebar)
        .environment(\.managedObjectContext, macModuleContext)
        .formStyle(.grouped)
        // Share, for the same reason: on the detail column it never reached
        // a pushed screen's Share button.
        .presentsShareSheetsWithoutOutcome()
        // Menu-bar shortcuts (⌘0 for Overview, ⌘1 onward per visible tracker)
        // act on this window's selection, handed to BhavikApp's commands as
        // the focused scene's value. They used to go by a notification every
        // window listened for, so with a second window open (File ▸ New
        // Window) ⌘2 switched both of them.
        .focusedSceneValue(\.trackerSelection, $selectedModule)
        #if DEBUG
        // `-MacOpenTracker fuel` (or `fuel/trends`) opens a tracker, on a
        // section, at launch: the only way to look at a tracker's Mac layout
        // from a script, since nothing outside the app can click the sidebar
        // without Accessibility access. `trips/next[/map]` opens the nearest
        // trip not yet over, on a face. Navigation only — it writes nothing.
        .onAppear {
            guard let raw = UserDefaults.standard.string(forKey: "MacOpenTracker") else { return }
            let parts = raw.split(separator: "/").map(String.init)
            guard let first = parts.first, let module = SelectedModule(rawValue: RetiredTracker.current(first)) else { return }
            if module == .trips, parts.count > 1, parts[1] == "next" {
                openTripID = trips
                    .filter { !$0.isArchived && $0.endDate >= .now }
                    .min { $0.startDate < $1.startDate }?
                    .objectID
                if parts.count > 2, let section = TripSection(rawValue: parts[2]) { tripSection = section }
            } else if module == .finance, parts.count > 1, parts[1] == "perks" {
                CardPerksRouter.shared.isPending = true
            } else if parts.count > 1 {
                macSections[module] = parts[1]
            }
            selectedModule = module
        }
        #endif
        // Hiding the open tracker (from Settings, or on another device) would
        // otherwise leave it in the detail pane with no sidebar row selected
        // and no way back to it. Overview is always there to fall back to.
        .onChange(of: layoutStore.visibleModules) { _, visible in
            if let selectedModule, !visible.contains(selectedModule) { self.selectedModule = nil }
        }
        // A trip deleted or archived on another device goes back to the list
        // rather than leaving Trips on a trip that's gone.
        .onChange(of: tripResults.map(\.objectID)) { _, ids in
            if let openTripID, !ids.contains(openTripID) { self.openTripID = nil }
        }
    }

    #if os(macOS)
    /// The selected tracker's Core Data context, for the screens it pushes —
    /// see the split view's modifiers. Trips' (this level's own) for the
    /// Overview and the SwiftData trackers, which don't read it.
    private var macModuleContext: NSManagedObjectContext {
        switch selectedModule {
        case .fuel: fuelContext ?? tripContext
        case .explore: exploreContext ?? tripContext
        case .finance: financeContext ?? tripContext
        // A list and its titles are pushed screens: without this they'd
        // fetch watch lists from Trips' store.
        case .tv: tvListContext ?? tripContext
        case .recipes: recipesContext ?? tripContext
        case .todo: todoContext ?? tripContext
        case .meals: mealsContext ?? tripContext
        case .fantasy: fantasyContext ?? tripContext
        default: tripContext
        }
    }
    #endif

    /// The open trip, as the trip list inside Trips writes it. A different
    /// trip opens on Plan, as it does from the sidebar — the list used to
    /// write `openTripID` directly, so trip B opened on whatever face trip A
    /// was left on.
    private var openTripBinding: Binding<NSManagedObjectID?> {
        Binding {
            openTripID
        } set: { id in
            if id != openTripID { tripSection = .plan }
            openTripID = id
        }
    }

    /// The List's selection: Overview or a tracker. Choosing a tracker lands
    /// on the section it was last left on, and Trips on the trip it was last
    /// left on, as reopening a tab bar did.
    private var sidebarSelection: Binding<MacSidebarItem?> {
        Binding {
            selectedModule.map(MacSidebarItem.tracker) ?? .overview
        } set: { item in
            switch item {
            case .overview?:
                selectedModule = nil
            case .tracker(let module)?:
                selectedModule = module
            case nil:
                // A click on empty sidebar space clears a List's selection;
                // the detail pane stays as it was rather than going blank.
                break
            }
        }
    }

    private func sectionBinding(for module: SelectedModule) -> Binding<String> {
        Binding {
            macSections[module] ?? module.sections.first?.id ?? ""
        } set: {
            macSections[module] = $0
        }
    }

    /// The short figure at the trailing edge of a sidebar row — "Day 3", "36",
    /// "30.9" — or nothing when there's no single number worth showing. The
    /// Overview has the sentences.
    private func sidebarDetail(for module: SelectedModule, asOf now: Date) -> String? {
        switch module {
        case .trips: return TripTrackerModule.sidebarDetail(trips: trips, asOf: now)
        case .explore: return ExploreTrackerModule.sidebarDetail(guides: guides)
        case .fuel: return FuelTrackerModule.sidebarDetail(vehicles: vehicles)
        case .finance: return FinanceTrackerModule.sidebarDetail(months: financeMonths, container: financePersistentContainer)
        case .tv:
            // A count, not the list: `readyToWatch` built and sorted every
            // backlog episode on each render of the sidebar, which is every
            // click in it.
            let ready = Schedule.readyCount(episodes: episodes, asOf: now)
            return ready > 0 ? String(ready) : nil
        case .parcels:
            let onTheWay = parcels.count { !$0.status.isSettled }
            return onTheWay > 0 ? String(onTheWay) : nil
        case .recipes: return recipes.isEmpty ? nil : String(recipes.count)
        case .todo:
            // Today's and the overdue ones, what the module's own line counts.
            // A to-do a partner just deleted can still be in the results for a
            // moment, and reading its day then crashes.
            let today = TodoDay(now)
            let due = todos.count { todo in
                guard !todo.isDeleted, todo.managedObjectContext != nil, !todo.isDone, let day = todo.day else { return false }
                return day <= today
            }
            return due > 0 ? String(due) : nil
        case .gym, .meals, .fantasy: return nil
        }
    }
    #endif

    // MARK: - Overview cards: the Mac's Overview

    #if os(macOS)
    /// Each tracker's Overview card, fed from the queries above so no module
    /// reads another's data — the same arrangement as the phone's peeks.
    @ViewBuilder
    private func overviewCard(for module: SelectedModule, asOf now: Date) -> some View {
        let open = { selectedModule = module }
        switch module {
        case .trips:
            TripTrackerModule.overviewCard(trips: trips, asOf: now) { id, section in
                openTripID = id
                tripSection = section
                selectedModule = .trips
            }
        case .explore: ExploreTrackerModule.overviewCard(guides: guides, open: open)
        case .fuel: FuelTrackerModule.overviewCard(vehicles: vehicles, open: open)
        case .finance: FinanceTrackerModule.overviewCard(months: financeMonths, container: financePersistentContainer, open: open)
        case .gym: GymTrackerModule.overviewCard(sessions: sessions, asOf: now, open: open)
        case .tv: TVTrackerModule.overviewCard(shows: shows, episodes: episodes, asOf: now, open: open)
        case .parcels: ParcelTrackerModule.overviewCard(parcels: parcels, open: open)
        case .recipes: RecipeTrackerModule.overviewCard(recipes: recipes, asOf: now, open: open)
        case .todo: TodoTrackerModule.overviewCard(items: todos, asOf: now, open: open)
        case .meals: MealTrackerModule.overviewCard(entries: meals, container: mealsPersistentContainer, asOf: now, open: open)
        case .fantasy: FantasyTrackerModule.overviewCard(seasons: fantasySeasons, asOf: now, open: open)
        }
    }

    /// Only a trip under way has a day's plan to show; with nothing under way
    /// Trips lists what's coming up in the same height as every other row.
    private func overviewCardIsTall(_ module: SelectedModule, asOf now: Date) -> Bool {
        module == .trips && !TripTrackerModule.sidebarTrips(trips, asOf: now).underWay.isEmpty
    }
    #endif

    // MARK: - Shared: which module is which

    /// A tracker's root view. The bindings are the Mac sidebar's, which picks
    /// the section (or, for Trips, the trip and its face) in place of the
    /// module's own tab bar; the phone leaves them nil.
    @ViewBuilder
    private func moduleContent(
        for module: SelectedModule,
        section: Binding<String>? = nil,
        trip: Binding<NSManagedObjectID?>? = nil,
        tripSection: Binding<TripSection>? = nil
    ) -> some View {
        switch module {
        case .gym:
            GymTrackerModule.rootView(section: section)
        case .fuel:
            // Always set by the time a module can be opened — BhavikApp's
            // WindowGroup sets `\.fuelManagedObjectContext` and
            // `\.fuelPersistentContainer` unconditionally in `.init()`,
            // before any view (this one included) exists.
            FuelTrackerModule.rootView(context: fuelContext!, container: fuelPersistentContainer!, section: section)
        case .tv:
            // Always set by the time a module can be opened — BhavikApp's
            // WindowGroup sets `\.tvListManagedObjectContext` and
            // `\.tvListPersistentContainer` unconditionally in `.init()`.
            TVTrackerModule.rootView(context: tvListContext!, container: tvListPersistentContainer!, section: section)
        case .parcels:
            ParcelTrackerModule.rootView(section: section)
        case .trips:
            // Always set by the time a module can be opened — BhavikApp's
            // WindowGroup sets `\.tripPersistentContainer` unconditionally in
            // `.init()`, before any view (this one included) exists.
            TripTrackerModule.rootView(
                context: tripContext,
                container: tripPersistentContainer!,
                trip: trip,
                tripSection: tripSection
            )
        case .explore:
            // Always set by the time a module can be opened — BhavikApp's
            // WindowGroup sets `\.exploreManagedObjectContext` and
            // `\.explorePersistentContainer` unconditionally in `.init()`,
            // before any view (this one included) exists. One section, so
            // nothing for the sidebar to pick.
            ExploreTrackerModule.rootView(context: exploreContext!, container: explorePersistentContainer!)
        case .finance:
            // Always set by the time a module can be opened — BhavikApp's
            // WindowGroup sets `\.financeManagedObjectContext` and
            // `\.financePersistentContainer` unconditionally in `.init()`,
            // before any view (this one included) exists.
            FinanceTrackerModule.rootView(context: financeContext!, container: financePersistentContainer!, section: section)
                .environment(\.financeNumbersExporter, .forThisPlatform)
        case .recipes:
            // Always set by the time a module can be opened — BhavikApp's
            // WindowGroup sets `\.recipesManagedObjectContext` and
            // `\.recipesPersistentContainer` unconditionally in `.init()`,
            // before any view (this one included) exists.
            RecipeTrackerModule.rootView(context: recipesContext!, container: recipesPersistentContainer!, section: section)
        case .todo:
            // Always set by the time a module can be opened — BhavikApp's
            // WindowGroup sets `\.todoManagedObjectContext` and
            // `\.todoPersistentContainer` unconditionally in `.init()`,
            // before any view (this one included) exists.
            TodoTrackerModule.rootView(context: todoContext!, container: todoPersistentContainer!, section: section)
        case .meals:
            // Always set by the time a module can be opened, as To-Do's are.
            MealTrackerModule.rootView(context: mealsContext!, container: mealsPersistentContainer!, section: section)
        case .fantasy:
            // Always set by the time a module can be opened, as To-Do's are.
            FantasyTrackerModule.rootView(context: fantasyContext!, container: fantasyPersistentContainer!, section: section)
        }
    }

    private func detail(for module: SelectedModule) -> String {
        switch module {
        case .trips: TripTrackerModule.homeDetail(trips: trips)
        // Counts only, so no pins needed — order doesn't change a total.
        case .explore: GuideSummary.homeDetail(for: guides.map { GuideSummary.summarize($0) })
        case .gym: gymDetail
        case .tv: tvDetail
        case .parcels: parcelDetail
        case .fuel: fuelDetail
        case .finance: FinanceTrackerModule.homeDetail(months: financeMonths, container: financePersistentContainer)
        case .recipes: RecipeTrackerModule.homeDetail(recipes: recipes)
        case .todo: TodoTrackerModule.homeDetail(items: todos, asOf: hubNow)
        case .meals: MealTrackerModule.homeDetail(entries: meals, container: mealsPersistentContainer, asOf: hubNow)
        case .fantasy: FantasyTrackerModule.homeDetail(seasons: fantasySeasons, asOf: hubNow)
        }
    }

    @ViewBuilder
    private func peek(for module: SelectedModule) -> some View {
        switch module {
        case .trips: TripTrackerModule.homePeek(trips: trips)
        case .explore: ExploreTrackerModule.homePeek(guides: guides)
        case .gym: GymTrackerModule.homePeek(sessions: sessions)
        case .tv: TVTrackerModule.homePeek(episodes: episodes)
        case .parcels: ParcelTrackerModule.homePeek(parcels: parcels)
        case .fuel: FuelTrackerModule.homePeek(vehicles: vehicles)
        case .finance: FinanceTrackerModule.homePeek(months: financeMonths, container: financePersistentContainer)
        case .recipes: RecipeTrackerModule.homePeek(recipes: recipes)
        case .todo: TodoTrackerModule.homePeek(items: todos, asOf: hubNow)
        case .meals: MealTrackerModule.homePeek(entries: meals, container: mealsPersistentContainer, asOf: hubNow)
        case .fantasy: FantasyTrackerModule.homePeek(seasons: fantasySeasons, asOf: hubNow)
        }
    }

    @ViewBuilder
    private func contextMenuItems(for module: SelectedModule) -> some View {
        openButton(module.accent.name, module)
        // Fuel is the one module whose peek can jump straight into a specific
        // car rather than just opening the module.
        if module == .fuel, vehicles.count > 1 {
            ForEach(VehicleSummary.fleet(vehicles)) { summary in
                Button {
                    selectedVehicleName = summary.name
                    selectedModule = .fuel
                } label: {
                    Label("Open \(summary.name)", systemImage: "car.fill")
                }
            }
        }
        // A transaction typed in from the hub, the moment it's paid, without
        // going through Summary and Spending to the + first.
        if module == .finance, FinanceTrackerModule.canAddTransaction(context: financeContext, container: financePersistentContainer) {
            Button {
                isAddingFinanceTransaction = true
            } label: {
                Label("Add Transaction", systemImage: "plus")
            }
        }
    }

    private func openButton(_ name: String, _ module: SelectedModule) -> some View {
        Button {
            selectedModule = module
        } label: {
            Label("Open \(name)", systemImage: "arrow.up.forward.app")
        }
    }

    #if os(iOS)
    /// What the Home Screen widget says about `module` on a given day.
    private func widgetDetail(for module: SelectedModule, asOf now: Date) -> WidgetSnapshot.Detail {
        switch module {
        case .trips:
            .init(headline: TripTrackerModule.homeDetail(trips: trips, asOf: now), lines: TripTrackerModule.widgetLines(trips: trips, asOf: now))
        case .explore:
            .init(headline: detail(for: module), lines: ExploreTrackerModule.widgetLines(guides: guides))
        case .gym:
            .init(headline: GymTrackerModule.widgetHeadline(sessions: sessions, asOf: now), lines: GymTrackerModule.widgetLines(sessions: sessions))
        case .tv:
            .init(
                headline: TVTrackerModule.homeDetail(shows: shows, episodes: episodes, asOf: now),
                lines: TVTrackerModule.widgetLines(episodes: episodes, asOf: now)
            )
        case .parcels:
            .init(headline: detail(for: module), lines: ParcelTrackerModule.widgetLines(parcels: parcels))
        case .fuel:
            .init(headline: detail(for: module), lines: FuelTrackerModule.widgetLines(vehicles: vehicles))
        case .finance:
            .init(
                headline: detail(for: module),
                lines: FinanceTrackerModule.widgetLines(months: financeMonths, container: financePersistentContainer)
            )
        case .recipes:
            .init(headline: detail(for: module), lines: RecipeTrackerModule.widgetLines(recipes: recipes, asOf: now))
        case .todo:
            .init(headline: TodoTrackerModule.homeDetail(items: todos, asOf: now), lines: TodoTrackerModule.widgetLines(items: todos, asOf: now))
        case .meals:
            .init(headline: MealTrackerModule.homeDetail(entries: meals, container: mealsPersistentContainer, asOf: now), lines: MealTrackerModule.widgetLines(entries: meals, container: mealsPersistentContainer, asOf: now))
        case .fantasy:
            .init(
                headline: FantasyTrackerModule.homeDetail(seasons: fantasySeasons, asOf: now),
                lines: FantasyTrackerModule.widgetLines(seasons: fantasySeasons, asOf: now)
            )
        }
    }
    #endif

    private var gymDetail: String {
        guard let last = sessions.first else { return "No workouts yet" }
        return "Last workout \(last.startedAt.formatted(.relative(presentation: .named)))"
    }

    private var tvDetail: String { TVTrackerModule.homeDetail(shows: shows, episodes: episodes) }

    private var parcelDetail: String {
        let onTheWay = parcels.count { !$0.status.isSettled }
        if onTheWay > 0 { return "\(counted(onTheWay, "order")) on the way" }
        return parcels.isEmpty ? "No orders" : "Nothing on the way"
    }

    // Used to describe `vehicles.first` alone, so a second car never appeared
    // on the hub. The string is built in FuelTracker, where it can be tested.
    private var fuelDetail: String {
        VehicleSummary.homeDetail(for: VehicleSummary.fleet(vehicles))
    }
}

/// Identifies a tracker across both platforms: the value iOS's fullScreenCover
/// presents by, macOS's sidebar selects by, and the menu-bar shortcut
/// notification carries by raw value.
enum SelectedModule: String, Identifiable, Hashable, CaseIterable {
    case trips
    case explore
    case gym
    case tv
    case parcels
    case fuel
    // Last, so an existing saved layout picks it up at the end of the list.
    // Points was a tracker of its own before it, and is part of it now;
    // whatever still names it goes through Core's `RetiredTracker`.
    case finance
    // And again. The raw value is also `RecipeAlerts.moduleID`, which a
    // tapped cooking timer opens by.
    case recipes
    // Last again, for `finance`'s reason.
    case todo
    // Last again. Raw values are also what `MealPlanReminder`'s notification
    // opens by.
    case meals
    case fantasy
    var id: String { rawValue }

    /// Name and color, for the hub, the sidebar, Settings and the Trackers menu.
    var accent: ModuleAccent {
        switch self {
        case .trips: TripTrackerModule.accent
        case .explore: ExploreTrackerModule.accent
        case .gym: GymTrackerModule.accent
        case .tv: TVTrackerModule.accent
        case .parcels: ParcelTrackerModule.accent
        case .fuel: FuelTrackerModule.accent
        case .finance: FinanceTrackerModule.accent
        case .recipes: RecipeTrackerModule.accent
        case .todo: TodoTrackerModule.accent
        case .meals: MealTrackerModule.accent
        case .fantasy: FantasyTrackerModule.accent
        }
    }

    var icon: String {
        switch self {
        case .trips: TripTrackerModule.symbolName
        case .explore: ExploreTrackerModule.symbolName
        case .gym: GymTrackerModule.symbolName
        case .tv: TVTrackerModule.symbolName
        case .parcels: ParcelTrackerModule.symbolName
        case .fuel: FuelTrackerModule.symbolName
        case .finance: FinanceTrackerModule.symbolName
        case .recipes: RecipeTrackerModule.symbolName
        case .todo: TodoTrackerModule.symbolName
        case .meals: MealTrackerModule.symbolName
        case .fantasy: FantasyTrackerModule.symbolName
        }
    }

    /// The module's own screens: its tabs on the phone, the rows nested under
    /// it in the Mac sidebar.
    var sections: [ModuleSection] {
        switch self {
        case .trips: TripTrackerModule.sections
        case .explore: ExploreTrackerModule.sections
        case .gym: GymTrackerModule.sections
        case .tv: TVTrackerModule.sections
        case .parcels: ParcelTrackerModule.sections
        case .fuel: FuelTrackerModule.sections
        case .finance: FinanceTrackerModule.sections
        case .recipes: RecipeTrackerModule.sections
        case .todo: TodoTrackerModule.sections
        case .meals: MealTrackerModule.sections
        case .fantasy: FantasyTrackerModule.sections
        }
    }

}

extension SelectedModule {
    /// The same picture as `icon` as a line drawing. On the phone every
    /// tracker's is the one colour, and filled ones read as eleven blots.
    var lineIcon: String {
        switch self {
        case .trips: "suitcase.rolling"
        case .explore: "map"
        case .gym: "dumbbell"
        case .tv: "tv"
        case .parcels: "shippingbox"
        case .fuel: "fuelpump"
        case .finance: "chart.line.uptrend.xyaxis"
        case .recipes: "frying.pan"
        case .todo: "checklist"
        case .meals: "fork.knife"
        case .fantasy: "football"
        }
    }

    /// What home's + calls a new one.
    var addTitle: String {
        switch self {
        case .trips: "Trip"
        case .explore: "Guide"
        case .gym: "Workout"
        case .tv: "Show"
        case .parcels: "Order"
        case .fuel: "Fill-up"
        case .finance: "Spending"
        case .recipes: "Recipe"
        case .todo: "To-do"
        case .meals: "Dinner"
        case .fantasy: "Fantasy season"
        }
    }
}

#if os(macOS)
extension FocusedValues {
    /// The key window's open tracker — nil is the Overview — for BhavikApp's
    /// ⌘0… Trackers menu. A Scene's `.commands` sits outside the WindowGroup
    /// and has no direct line to HomeView's own state; a focused value is
    /// that line, and it reaches only the window in front.
    @Entry var trackerSelection: Binding<SelectedModule?>?
}
#endif

#if os(macOS)
/// What a Mac sidebar row stands for.
enum MacSidebarItem: Hashable {
    case overview
    case tracker(SelectedModule)
}

/// A tracker's sidebar row: its symbol in its colour, its name, and a short
/// figure as the system's own badge — the way Mail and Notes draw theirs.
///
/// It used to be a filled 22pt tile (the phone hub's icon, shrunk) and the
/// figure as hand-set 11pt text, which read as an iPhone settings list
/// dropped into a Mac window.
private struct MacSidebarRow: View {
    let accent: ModuleAccent
    let icon: String
    let detail: String?

    var body: some View {
        Label {
            Text(accent.name)
        } icon: {
            Image(systemName: icon)
                .foregroundStyle(accent.color)
        }
        .badge(detail.map { Text($0).monospacedDigit() })
    }
}

/// The foot of the sidebar: iCloud's state, when it last synced, and Refresh
/// — the Mac's answer to letting go of a pull.
private struct MacSyncFooter: View {
    let monitor: CloudSyncMonitor

    private var symbol: String {
        if monitor.isRefreshing { return "arrow.triangle.2.circlepath.icloud" }
        switch monitor.lastOutcome {
        case .failed?, .unavailable?, .notSyncing?: return "exclamationmark.icloud"
        default: return monitor.lastSyncedAt == nil ? "icloud" : "checkmark.icloud"
        }
    }

    /// Green only for "iCloud up to date", orange for the headlines that say
    /// it isn't — the same cases `CloudSyncStatusText.headline` reads.
    private var tint: AnyShapeStyle {
        if monitor.isRefreshing { return AnyShapeStyle(.secondary) }
        switch monitor.lastOutcome {
        case .failed?, .unavailable?, .notSyncing?: return AnyShapeStyle(.orange)
        default: return monitor.lastSyncedAt == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.green)
        }
    }

    var body: some View {
        // Re-read once a minute, so "5 min ago" doesn't sit frozen.
        TimelineView(.everyMinute) { context in
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 15))
                    .foregroundStyle(tint)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(CloudSyncStatusText.headline(
                        lastSyncedAt: monitor.lastSyncedAt,
                        isRefreshing: monitor.isRefreshing,
                        lastOutcome: monitor.lastOutcome
                    ))
                    .font(.system(size: 12, weight: .semibold))
                    Text(CloudSyncStatusText.synced(monitor.lastSyncedAt, isRefreshing: monitor.isRefreshing, asOf: context.date))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 4)
                Button {
                    Task { await monitor.refresh() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .disabled(monitor.isRefreshing)
                .accessibilityLabel("Refresh from iCloud")
                .help("Refresh from iCloud (⌘R)")
            }
            // Why a refresh that brought nothing in ended as it did — the long
            // form the footer has no room for.
            .help(monitor.lastOutcome.flatMap(CloudSyncStatusText.message(for:)) ?? "")
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }
}
#endif
