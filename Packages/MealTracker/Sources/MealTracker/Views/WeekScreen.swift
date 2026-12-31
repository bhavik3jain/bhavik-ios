import Core
import CoreData
import SwiftUI

/// This week's lunches and dinners, and any other week's by its arrows.
struct WeekScreen: View {
    @Environment(\.managedObjectContext) private var context
    @Environment(\.mealsPersistentContainer) private var container
    @Environment(\.moduleLayout) private var layout

    private var fetch = MealFetch()

    @State private var today = MealDay(.now)
    /// The week paged to; nil follows today, so a week that ends while the
    /// app is open gives way to the next.
    @State private var paged: MealWeek?
    @State private var hasScrolled = false
    @State private var showsPeople = false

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
        NavigationStack {
            ScrollViewReader { proxy in
                Group {
                    if layout == .sidebar {
                        MealWeekContent(week: week, today: today, shelf: shelf)
                    } else {
                        MealWeekContent(week: week, today: today, shelf: shelf)
                            .safeAreaInset(edge: .top, spacing: 0) { weekBar }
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
                }
                ToolbarItem(placement: .primaryAction) { menu(shelf) }
            }
        }
        .sheet(isPresented: $showsPeople) { MealPeopleView(today: today) }
        .keepsCurrent($today)
    }

    private func menu(_ shelf: MealShelf) -> some View {
        Menu {
            // Not over a week that's gone, which is what they ate.
            if week >= currentWeek, shelf.canAdd(in: container) {
                Button(week == currentWeek ? "Copy Last Week" : "Copy the Week Before", systemImage: "doc.on.doc") {
                    withAnimation { MealDesk(context: context, container: container).copyWeek(into: week, today: today) }
                }
                .disabled(MealCopy.plan(into: week, meals: shelf.meals, roster: shelf.roster, today: today).isEmpty)
            }
            Button("People", systemImage: "person.2") { showsPeople = true }
            Divider()
            ShareMealsButton()
        } label: {
            Label("More", systemImage: "ellipsis.circle")
        }
        .help("Copy last week, people and sharing")
    }

    // MARK: - Which week

    /// The phone's: under the title, where it stays put as the days scroll.
    private var weekBar: some View {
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
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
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
