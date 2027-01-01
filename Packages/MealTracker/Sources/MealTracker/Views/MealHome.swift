import Core
import SwiftUI

public extension MealTrackerModule {
    /// The home screen's one-line summary: "Tonight: Pasta".
    static func homeDetail(entries: [SharedMealEntry], asOf now: Date = .now) -> String {
        MealGlance(entries, asOf: now).homeDetail
    }

    /// What long-pressing Meals on the home screen shows: today's lunch and
    /// dinner, and tomorrow's dinner.
    @MainActor
    static func homePeek(entries: [SharedMealEntry], asOf now: Date = .now) -> some View {
        MealHomePeek(glance: MealGlance(entries, asOf: now))
    }

    /// The Mac Overview's Meals card: tonight, tomorrow, and how much of the
    /// week is settled.
    @MainActor
    static func overviewCard(entries: [SharedMealEntry], asOf now: Date = .now, open: @escaping () -> Void) -> some View {
        MealOverviewCard(glance: MealGlance(entries, asOf: now), open: open)
    }
}

struct MealHomePeek: View {
    let glance: MealGlance

    var body: some View {
        ModulePeekCard(accent: MealTrackerModule.accent, icon: MealTrackerModule.symbolName) {
            if glance.hasAny {
                VStack(alignment: .leading, spacing: 12) {
                    PeekRow(glance.lunch.summary, detail: "Lunch today")
                    PeekRow(glance.dinner.summary, detail: "Dinner tonight")
                    PeekRow(glance.tomorrow.summary, detail: "Dinner tomorrow")
                }
            } else {
                PeekEmpty("Nothing planned yet.")
            }
        }
    }
}

struct MealOverviewCard: View {
    let glance: MealGlance
    let open: () -> Void

    var body: some View {
        OverviewCard(accent: MealTrackerModule.accent, icon: MealTrackerModule.symbolName, open: open) {
            if !glance.hasAny {
                OverviewEmptyState("Nothing planned yet", message: "Plan the week's lunches and dinners.")
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    OverviewValue("\(glance.settledDinners) of 7", unit: "dinners")
                    OverviewCaption("settled this week")
                    Spacer(minLength: 6)
                    line("Tonight", glance.dinner)
                    line("Tomorrow", glance.tomorrow)
                }
            }
        }
    }

    private func line(_ title: String, _ plan: MealSlotPlan) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(title)
                .foregroundStyle(.secondary)
            Text(plan.summary)
                .foregroundStyle(plan.hasPlannedMeal ? .primary : .secondary)
        }
        .font(.system(size: 12))
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}
