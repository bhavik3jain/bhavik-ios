import Core
import CoreData
import SwiftUI

public enum MealTrackerModule {
    /// Olive. Two of them, because the one that reads on white is lost on
    /// black.
    public static let accent = ModuleAccent(
        name: "Meals",
        color: Color(light: Color(hex: 0x6B7A12), dark: Color(hex: 0x7F9020))
    )

    /// The white-on-accent symbol on the hub row, the Mac sidebar tile and
    /// its Overview card.
    public static let symbolName = "fork.knife"

    /// Its tabs on the phone and, in the same order, the segments in the
    /// Mac's toolbar. The first is where the module opens.
    public static let sections = [
        ModuleSection("week", title: "Week", systemImage: "calendar"),
        ModuleSection("history", title: "Past Weeks", systemImage: "clock.arrow.circlepath"),
        ModuleSection("ideas", title: "Ideas", systemImage: "lightbulb"),
    ]

    /// No SwiftData models: Meals was built on Core Data from the start so a
    /// plan can be shared. See `MealModel`.
    ///
    /// `context` and `container` are the module's own store, built in
    /// `BhavikApp.init()` — re-scoped onto the standard keys here so every
    /// view below reads `@Environment(\.managedObjectContext)` and
    /// `\.mealsPersistentContainer`, exactly as To-Do does.
    ///
    /// `section` is the Mac sidebar's selection, which picks the section in
    /// place of the section pill; leave it nil on the phone.
    @MainActor
    public static func rootView(
        context: NSManagedObjectContext,
        container: NSPersistentCloudKitContainer,
        section: Binding<String>? = nil
    ) -> some View {
        MealRootView(section: section)
            .environment(\.managedObjectContext, context)
            .environment(\.mealsPersistentContainer, container)
    }
}
