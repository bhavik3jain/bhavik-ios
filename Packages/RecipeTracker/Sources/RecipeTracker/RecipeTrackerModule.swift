import Core
import CoreData
import SwiftUI

public enum RecipeTrackerModule {
    /// Lal mirch red. Two reds, because #A31A21 is unreadable as text on
    /// black; white reads on both. See `RecipeColors` for the rest of them.
    public static let accent = ModuleAccent(
        name: "Recipes",
        color: Color(light: Color(hex: 0xA31A21), dark: Color(hex: 0xD44246))
    )

    /// The white-on-accent symbol on the hub row, the Mac sidebar tile and
    /// its Overview card.
    public static let symbolName = "frying.pan.fill"

    /// One section: the recipes. Cooking, adding and reminding all start from
    /// one of them.
    public static let sections = [
        ModuleSection("recipes", title: "Recipes", systemImage: "book.closed"),
    ]

    /// No SwiftData models: Recipes was built on Core Data from the start so
    /// a cookbook can be shared with a partner. See `RecipeModel`.
    ///
    /// `context` and `container` are the module's own store, built in
    /// `BhavikApp.init()` — re-scoped onto the standard keys here so every
    /// view below reads `@Environment(\.managedObjectContext)` and
    /// `\.recipesPersistentContainer`, exactly as Finance does.
    ///
    /// `section` is the Mac sidebar's selection, which picks the section in
    /// place of the section pill; leave it nil on the phone.
    @MainActor
    public static func rootView(
        context: NSManagedObjectContext,
        container: NSPersistentCloudKitContainer,
        section: Binding<String>? = nil
    ) -> some View {
        RecipesRootView(section: section)
            .environment(\.managedObjectContext, context)
            .environment(\.recipesPersistentContainer, container)
    }
}
