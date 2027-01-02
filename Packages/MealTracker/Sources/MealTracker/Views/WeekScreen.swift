import Core
import CoreData
import SwiftUI

/// This week's lunches and dinners, and any other week's by its arrows.
struct WeekScreen: View {
    @Environment(\.managedObjectContext) private var context
    @Environment(\.mealsPersistentContainer) private var container
    @Environment(\.moduleLayout) private var layout
    @Environment(\.mealAdvisor) private var advisor
    @Environment(\.mealAdvisorEnabled) private var isAdvisorEnabled

    private var fetch = MealFetch()

    @State private var today = MealDay(.now)
    /// The week paged to; nil follows today, so a week that ends while the
    /// app is open gives way to the next.
    @State private var paged: MealWeek?
    @State private var hasScrolled = false
    @State private var showsHousehold = false
    /// The week being suggested for.
    @State private var suggesting: MealWeek?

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
        NavigationStack {
            ScrollViewReader { proxy in
                Group {
                    if layout == .sidebar {
                        MealWeekContent(week: week, today: today, shelf: shelf)
                            .safeAreaInset(edge: .top, spacing: 0) { MealHouseholdNoticeView(household: shelf.household) }
                    } else {
                        MealWeekContent(week: week, today: today, shelf: shelf)
                            .safeAreaInset(edge: .top, spacing: 0) {
                                VStack(spacing: 0) {
                                    weekBar(suggestsFor: openSlots)
                                    MealHouseholdNoticeView(household: shelf.household)
                                }
                            }
                    }
                }
                .onAppear {
                    guard !hasScrolled else { return }
                    hasScrolled = true
                    scroll(proxy)
                }
                .onChange(of: week) {
                    // On the next turn: the new week's rows aren't there yet.
                    Task { scroll(proxy) }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .moduleSubtitle(MealDayText.range(week))
            .toolbar {
                if layout == .sidebar {
                    ToolbarItemGroup(placement: .primaryAction) { pagers }
                    if openSlots > 0 {
                        ToolbarItem(placement: .primaryAction) {
                            suggestButton.labelStyle(.titleAndIcon)
                        }
                    }
                }
                ToolbarItem(placement: .primaryAction) { menu(shelf, openSlots: openSlots) }
            }
        }
        .mealHousehold(isPresented: $showsHousehold, today: today)
        .sheet(item: $suggesting) { MealSuggestionsSheet(week: $0, today: today) }
        .keepsCurrent($today)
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

    // MARK: - Suggesting

    /// How many lunches and dinners are left to plan in a week that isn't
    /// over; none for someone who can't add any.
    private func openSlots(_ shelf: MealShelf) -> Int {
        guard shelf.canAdd, week >= currentWeek else { return 0 }
        return MealSuggestionEngine.openSlots(in: week, meals: shelf.meals, roster: shelf.roster, today: today).count
    }

    private var suggestButton: some View {
        Button("Suggest Meals", systemImage: advisor.availability(isEnabled: isAdvisorEnabled).symbolName) { suggesting = week }
            .help("Suggest meals for what's still open this week")
    }

    private func menu(_ shelf: MealShelf, openSlots: Int) -> some View {
        Menu {
            if week >= currentWeek, shelf.canAdd {
                suggestButton.disabled(openSlots == 0)
            }
            // Not over a week that's gone, which is what they ate.
            if week >= currentWeek, shelf.canAdd {
                Button(week == currentWeek ? "Copy Last Week" : "Copy the Week Before", systemImage: "doc.on.doc") {
                    withAnimation { MealDesk(context: context, container: container).copyWeek(into: week, today: today) }
                }
                .disabled(MealCopy.plan(into: week, meals: shelf.meals, roster: shelf.roster, today: today).isEmpty)
            }
            Button("Household", systemImage: "person.2") { showsHousehold = true }
        } label: {
            Label("More", systemImage: "ellipsis.circle")
        }
        .help("Suggest meals, copy last week, and who you plan with")
    }

    // MARK: - Which week

    /// The phone's: under the title, where it stays put as the days scroll.
    private func weekBar(suggestsFor openSlots: Int) -> some View {
        VStack(spacing: 8) {
            weekPager
            if openSlots > 0 {
                suggestButton
                    .font(.subheadline)
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .accessibilityHint("\(counted(openSlots, "meal")) still to plan")
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private var weekPager: some View {
        HStack {
            pageButton("Previous Week", symbol: "chevron.left", to: week.previous)
            Spacer()
            VStack(spacing: 2) {
                Text(MealDayText.range(week))
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .monospacedDigit()
                if week != currentWeek {
                    Button("This Week") { page(to: currentWeek) }
                        .font(.caption)
                }
            }
            Spacer()
            pageButton("Next Week", symbol: "chevron.right", to: week.next)
        }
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
                .frame(minWidth: 32, minHeight: 32)
                .contentShape(.rect)
        }
        .help(title)
    }

    private func page(to week: MealWeek) {
        paged = week == currentWeek ? nil : week
    }

    /// To today, or to the start of a week it isn't in.
    private func scroll(_ proxy: ScrollViewProxy) {
        proxy.scrollTo(week.contains(today) ? today : week.start, anchor: .top)
    }
}
