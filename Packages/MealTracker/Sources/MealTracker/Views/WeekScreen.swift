import Core
import CoreData
import SwiftUI

/// This week's meals, and any other week's by its arrows.
struct WeekScreen: View {
    @Environment(\.managedObjectContext) private var context
    @Environment(\.mealsPersistentContainer) private var container
    @Environment(\.moduleLayout) private var layout
    @Environment(\.mealAdvisor) private var advisor
    @Environment(\.mealAdvisorEnabled) private var isAdvisorEnabled
    @Environment(\.scenePhase) private var scenePhase
    @Environment(MealRouter.self) private var router: MealRouter?

    private var fetch = MealFetch()

    @State private var today = MealDay(.now)
    /// The week paged to; nil follows today, so a week that ends while the
    /// app is open gives way to the next.
    @State private var paged: MealWeek?
    @State private var hasScrolled = false
    @State private var showsHousehold = false
    /// The week being suggested for.
    @State private var suggesting: MealWeek?
    /// The meal that's open.
    @State private var sheet: MealWeekSheet?
    @State private var showsTimes = false
    /// For what's due, once a minute.
    @State private var now = Date.now
    @State private var hearing = MealPrepReminders.Hearing.on

    private var currentWeek: MealWeek { MealWeek(containing: today) }
    private var week: MealWeek { paged ?? currentWeek }

    private var title: String {
        switch week {
        case currentWeek: "This Week"
        case currentWeek.next: "Next Week"
        default: "Week"
        }
    }

    var body: some View {
        let shelf = fetch.shelf
        let openSlots = openSlots(shelf)
        let prep = prep(shelf)
        NavigationStack {
            ScrollViewReader { proxy in
                Group {
                    if layout == .sidebar {
                        MealWeekContent(week: week, today: today, shelf: shelf, sheet: $sheet) { prepSection(prep) }
                            .safeAreaInset(edge: .top, spacing: 0) { MealHouseholdNoticeView(household: shelf.household) }
                    } else {
                        MealWeekContent(week: week, today: today, shelf: shelf, sheet: $sheet) {
                            lead(shelf)
                            prepSection(prep)
                            suggestSection(openSlots)
                        }
                        .safeAreaInset(edge: .top, spacing: 0) {
                            VStack(spacing: 0) {
                                weekBar
                                MealHouseholdNoticeView(household: shelf.household)
                            }
                        }
                    }
                }
                .onAppear {
                    guard !hasScrolled else { return }
                    hasScrolled = true
                    if layout == .sidebar { scroll(proxy, toPrep: !prep.isEmpty) }
                }
                .onChange(of: week) {
                    // The phone's starts at its top, which is today.
                    guard layout == .sidebar else { return }
                    // On the next turn: the new week's rows aren't there yet.
                    Task { scroll(proxy, toPrep: !prep.isEmpty) }
                }
            }
            .navigationTitle(title)
            .moduleScreen()
            .navigationBarTitleDisplayMode(.inline)
            .moduleSubtitle(MealDayText.range(week))
            .toolbar {
                if layout == .sidebar {
                    ToolbarItemGroup(placement: .primaryAction) { pagers }
                    if openSlots > 0 {
                        BarItem {
                            suggestButton.labelStyle(.titleAndIcon)
                        }
                    }
                }
                if layout == .tabs, shelf.canAdd, week >= currentWeek {
                    BarItem { addMenu }
                }
                BarItem { menu(shelf) }
            }
        }
        .mealHousehold(isPresented: $showsHousehold, today: today)
        .sheet(isPresented: $showsTimes, onDismiss: refreshPrep) {
            MealTimesSheet(household: shelf.household, canEdit: shelf.canAdd)
        }
        .sheet(item: $suggesting) { MealSuggestionsSheet(week: $0, today: today) }
        .keepsCurrent($today)
        .keepsMealsBusy("week", while: isBusy)
        .onChange(of: router?.pending, initial: true) { follow(shelf) }
        .onChange(of: router?.isBusy) { follow(shelf) }
        .onChange(of: shelf.meals.isEmpty) { follow(shelf) }
        .onChange(of: sheet) { refreshPrep() }
        .onChange(of: scenePhase) { if scenePhase == .active { refreshPrep() } }
        .onReceive(NotificationCenter.default.publisher(for: PrepCoverage.didChange)) { _ in refreshPrep() }
        .task {
            refreshPrep()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                now = .now
            }
        }
        .debugOpensFirstItem { showsHousehold = true }
        #if DEBUG
        .task {
            // `-MealOpenSuggestions this` (or `next`) opens Suggest Meals once
            // the seed is in: the way to its Mac layout from a script.
            guard let which = UserDefaults.standard.string(forKey: "MealOpenSuggestions") else { return }
            try? await Task.sleep(for: .seconds(2))
            if which == "next" { page(to: currentWeek.next) }
            suggesting = week
        }
        #endif
    }

    // MARK: - The phone's lead

    /// What's next to eat, or tonight's dinner still to plan, over this week.
    @ViewBuilder
    private func lead(_ shelf: MealShelf) -> some View {
        if week == currentWeek {
            let ahead = MealAhead(shelf.meals, roster: shelf.roster, times: shelf.household.times, asOf: now)
            if ahead.openDinner != nil || !ahead.coming.isEmpty {
                Section {
                    NextMealCard(ahead: ahead, canAdd: shelf.canAdd) { sheet = .edit($0) }
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
            }
        }
    }

    @ViewBuilder
    private func suggestSection(_ openSlots: Int) -> some View {
        if openSlots > 0 {
            Section {
                Button { suggesting = week } label: {
                    LookRow("Suggest Meals", systemImage: advisor.availability(isEnabled: isAdvisorEnabled).symbolName, value: "\(openSlots) to plan")
                }
                .buttonStyle(.pressable)
                .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
                .accessibilityHint("\(counted(openSlots, "meal")) still to plan")
            }
        }
    }

    // MARK: - Getting ready

    private static let prepID = "prep"

    private var isBusy: Bool { sheet != nil || showsHousehold || showsTimes || suggesting != nil }

    /// Only over this week. What's further off is on its meal.
    private func prep(_ shelf: MealShelf) -> [MealPrepTask] {
        guard week == currentWeek, shelf.meals.contains(where: { !$0.prep.isEmpty && $0.day >= today }) else { return [] }
        return MealPrepPlanner.soon(MealPrepPlanner.tasks(
            meals: shelf.meals, ideas: shelf.ideas, roster: shelf.roster, times: shelf.household.times,
            covers: PrepCoverage.covers(), asOf: now
        ), asOf: now)
    }

    @ViewBuilder
    private func prepSection(_ tasks: [MealPrepTask]) -> some View {
        if !tasks.isEmpty {
            let rows = MealPrepRows(tasks: tasks, now: now, hearing: hearing, open: { sheet = .edit($0) }, changed: refreshPrep)
            if layout == .sidebar {
                VStack(alignment: .leading, spacing: 8) { rows }
                    .padding(14)
                    .background(.background, in: .rect(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.separator.opacity(0.7)))
                    .id(Self.prepID)
            } else {
                Section { rows }
                    .id(Self.prepID)
            }
        }
    }

    private func refreshPrep() {
        now = .now
        Task { hearing = await MealPrepReminders.hearing() }
    }

    /// Opens the meal a reminder was tapped for, once nothing else is open,
    /// on the day it's on now.
    private func follow(_ shelf: MealShelf) {
        guard let router, let destination = router.pending, !router.isBusy, !isBusy else { return }
        // A tap that launched the app arrives before the meals have loaded.
        guard !shelf.meals.isEmpty else { return }
        router.pending = nil
        let ref = destination.ref(among: shelf.meals)
        page(to: MealWeek(containing: ref.day))
        // It may have been taken off since: the week it was in says so.
        if !shelf.plan(ref).isEmpty { sheet = .edit(ref) }
    }

    // MARK: - Suggesting

    /// How many lunches and dinners are left to plan in a week that isn't
    /// over; none for someone who can't add any. Breakfasts don't count: a
    /// button that stays up for seven empty ones is nagging.
    private func openSlots(_ shelf: MealShelf) -> Int {
        guard shelf.canAdd, week >= currentWeek else { return 0 }
        return MealSuggestionEngine.openSlots(in: week, meals: shelf.meals, ideas: shelf.ideas, roster: shelf.roster, today: today)
            .count { $0.slot != .breakfast }
    }

    /// Breakfast included, which the menu's Suggest Meals is there for.
    private func canSuggest(_ shelf: MealShelf) -> Bool {
        !MealSuggestionEngine.openSlots(in: week, meals: shelf.meals, ideas: shelf.ideas, roster: shelf.roster, today: today).isEmpty
    }

    private var suggestButton: some View {
        Button("Suggest Meals", systemImage: advisor.availability(isEnabled: isAdvisorEnabled).symbolName) { suggesting = week }
            .help("Suggest meals for what's still open this week")
    }

    /// Today's meals, or the first day's of a week to come.
    private var addMenu: some View {
        let day = week.contains(today) ? today : week.start
        return Menu {
            Section(day == today ? "Today" : MealDayText.weekday(day)) {
                ForEach(MealSlot.daily, id: \.self) { slot in
                    Button(slot.title) { sheet = .edit(MealSlotRef(day: day, slot: slot)) }
                }
                Button("Extra Meal") { sheet = .edit(.extra(on: day)) }
            }
        } label: {
            Label("Add Meal", systemImage: "plus")
        }
    }

    private func menu(_ shelf: MealShelf) -> some View {
        Menu {
            if week >= currentWeek, shelf.canAdd {
                suggestButton.disabled(!canSuggest(shelf))
            }
            // Not over a week that's gone, which is what they ate.
            if week >= currentWeek, shelf.canAdd {
                Button(week == currentWeek ? "Copy Last Week" : "Copy the Week Before", systemImage: "doc.on.doc") {
                    withAnimation { MealDesk(context: context, container: container).copyWeek(into: week, today: today) }
                }
                .disabled(MealCopy.plan(into: week, meals: shelf.meals, roster: shelf.roster, today: today).isEmpty)
            }
            Button("Times & Reminders", systemImage: "bell") { showsTimes = true }
            Button("Household", systemImage: "person.2") { showsHousehold = true }
        } label: {
            Label("More", systemImage: layout.moreSymbol)
        }
        .help("Suggest meals, copy last week, meal times and reminders, and who you plan with")
    }

    // MARK: - Which week

    /// The phone's: under the title, where it stays put as the days scroll.
    private var weekBar: some View {
        HStack {
            pageButton("Previous Week", symbol: "chevron.left", to: week.previous)
            Spacer(minLength: 0)
            Text(MealDayText.range(week))
                .lookFont(15, .medium, relativeTo: .subheadline)
                .monospacedDigit()
                .foregroundStyle(Look.secondary)
            if week != currentWeek {
                Button("This Week") { page(to: currentWeek) }
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
            }
            Spacer(minLength: 0)
            pageButton("Next Week", symbol: "chevron.right", to: week.next)
        }
        // One line between two chevrons has no room to grow past this.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, Look.margin)
        .background(Look.page)
    }

    @ViewBuilder
    private var pagers: some View {
        pageButton("Previous Week", symbol: "chevron.left", to: week.previous)
        if week != currentWeek {
            Button("This Week") { page(to: currentWeek) }
        }
        pageButton("Next Week", symbol: "chevron.right", to: week.next)
    }

    private func pageButton(_ title: String, symbol: String, to week: MealWeek) -> some View {
        Button { page(to: week) } label: {
            Label(title, systemImage: symbol)
                .labelStyle(.iconOnly)
                .frame(minWidth: layout.tapHeight(mac: 32), minHeight: layout.tapHeight(mac: 32))
                .contentShape(.rect)
        }
        .help(title)
    }

    private func page(to week: MealWeek) {
        paged = week == currentWeek ? nil : week
    }

    /// To today, with what there is to get ready over it, or to the start of a week it isn't in.
    private func scroll(_ proxy: ScrollViewProxy, toPrep: Bool) {
        if toPrep {
            proxy.scrollTo(Self.prepID, anchor: .top)
        } else {
            proxy.scrollTo(week.contains(today) ? today : week.start, anchor: .top)
        }
    }
}
