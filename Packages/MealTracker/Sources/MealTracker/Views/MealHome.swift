import Core
import CoreData
import SwiftUI

public extension MealTrackerModule {
    /// The home screen's one-line summary: "Tonight: Pasta".
    @MainActor
    static func homeDetail(entries: [SharedMealEntry], container: NSPersistentCloudKitContainer?, asOf now: Date = .now) -> String {
        MealGlance(entries, container: container, asOf: now).homeDetail
    }

    /// What long-pressing Meals on the home screen shows: today's lunch and
    /// dinner, tomorrow's dinner, and today's breakfast and extras when there
    /// are any.
    @MainActor
    static func homePeek(entries: [SharedMealEntry], container: NSPersistentCloudKitContainer?, asOf now: Date = .now) -> some View {
        MealHomePeek(glance: MealGlance(entries, container: container, asOf: now))
    }

    /// The Mac Overview's Meals card: tonight, tomorrow, and how much of the
    /// week is settled.
    @MainActor
    static func overviewCard(entries: [SharedMealEntry], container: NSPersistentCloudKitContainer?, asOf now: Date = .now, open: @escaping () -> Void) -> some View {
        MealOverviewCard(glance: MealGlance(entries, container: container, asOf: now), open: open)
    }
}

struct MealHomePeek: View {
    let glance: MealGlance

    var body: some View {
        ModulePeekCard(accent: MealTrackerModule.accent, icon: MealTrackerModule.symbolName) {
            if glance.hasAny {
                VStack(alignment: .leading, spacing: 12) {
                    if !glance.breakfast.isEmpty { PeekRow(glance.breakfast.summary, detail: "Breakfast today") }
                    PeekRow(glance.lunch.summary, detail: "Lunch today")
                    PeekRow(glance.dinner.summary, detail: "Dinner tonight")
                    ForEach(glance.extras) { PeekRow($0.summary, detail: "\($0.title) today") }
                    PeekRow(glance.tomorrow.summary, detail: "Dinner tomorrow")
                }
            } else {
                PeekEmpty(glance.isWaiting ? "Nothing has arrived from the shared household yet." : "Nothing planned yet.")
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
                OverviewEmptyState(
                    glance.isWaiting ? "No shared meals yet" : "Nothing planned yet",
                    message: glance.isWaiting ? "Nothing has arrived from the shared household." : "Plan what the week's meals are."
                )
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
