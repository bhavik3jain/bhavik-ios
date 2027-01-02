import Core
import CoreData
import Foundation

public extension MealTrackerModule {
    /// The Home Screen widget's lines. Tonight's dinner is the headline.
    @MainActor
    static func widgetLines(entries: [SharedMealEntry], container: NSPersistentCloudKitContainer?, asOf now: Date) -> [WidgetLine] {
        let glance = MealGlance(entries, container: container, asOf: now)
        guard glance.hasAny else { return [] }
        return [
            WidgetLine("Lunch: \(glance.lunch.summary)"),
            WidgetLine("Tomorrow: \(glance.tomorrow.summary)"),
        ]
    }
}
