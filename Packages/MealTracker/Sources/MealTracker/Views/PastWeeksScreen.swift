import Core
import CoreData
import SwiftUI

/// What they've been eating: the weeks gone by, and every day a meal was had.
struct PastWeeksScreen: View {
    private var fetch = MealFetch()
    @State private var today = MealDay(.now)
    @State private var path: [MealWeek] = []
    @State private var query = ""

    var body: some View {
        let shelf = fetch.shelf
        let weeks = MealHistory.weeks(shelf.meals, roster: shelf.roster, today: today)
        let isSearching = MealText.trimmed(query) != nil
        let hits = isSearching ? MealHistory.search(query, in: shelf.meals, roster: shelf.roster, today: today) : []
        NavigationStack(path: $path) {
            ModuleList {
                if isSearching {
                    Section {
                        ForEach(hits) { hit in
                            NavigationLink(value: MealWeek(containing: hit.day)) { HitRow(hit: hit) }
                        }
                    } header: {
                        if !hits.isEmpty { Text(counted(hits.count, "time")) }
                    }
                } else {
                    ForEach(weeks) { week in
                        NavigationLink(value: week.week) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(MealDayText.range(week.week))
                                    .fontWeight(.semibold)
                                    .monospacedDigit()
                                Text(week.summary)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(3)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
            .overlay {
                if isSearching, hits.isEmpty {
                    ContentUnavailableView.search(text: query)
                } else if !isSearching, weeks.isEmpty {
                    ModuleEmpty("No past weeks", systemImage: "clock.arrow.circlepath", message: "Once a week with meals in it is over, it's kept here.")
                }
            }
            .refreshesFromCloud()
            .searchable(text: $query, prompt: "Search meals")
            .navigationTitle("Past Weeks")
            .moduleScreen()
            .navigationDestination(for: MealWeek.self) { PastWeekScreen(week: $0) }
            .debugOpensFirstItem { path = weeks.first.map { [$0.week] } ?? [] }
        }
        .keepsCurrent($today)
    }
}

private struct HitRow: View {
    let hit: MealHistory.Hit

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(hit.title)
                .fontWeight(.medium)
            Text([MealDayText.full(hit.day), hit.slotTitle, hit.label].compactMap { $0 }.joined(separator: " · "))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

/// A week gone by, in full. What was written down wrong can still be put right.
private struct PastWeekScreen: View {
    let week: MealWeek
    private var fetch = MealFetch()
    @State private var today = MealDay(.now)
    @State private var sheet: MealWeekSheet?

    init(week: MealWeek) {
        self.week = week
    }

    var body: some View {
        MealWeekContent(week: week, today: today, shelf: fetch.shelf, sheet: $sheet)
            .navigationTitle(MealDayText.range(week))
            .navigationBarTitleDisplayMode(.inline)
            .keepsCurrent($today)
            .keepsMealsBusy("pastWeek", while: sheet != nil)
    }
}
