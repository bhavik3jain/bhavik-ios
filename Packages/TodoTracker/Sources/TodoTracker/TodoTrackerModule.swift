import Core
import CoreData
import SwiftUI

public enum TodoTrackerModule {
    /// Slate blue-grey. Two of them, because the one that reads on white is
    /// lost on black; white reads on both.
    public static let accent = ModuleAccent(
        name: "To-Do",
        color: Color(light: Color(hex: 0x475569), dark: Color(hex: 0x7C8DA6))
    )

    /// The white-on-accent symbol on the hub row, the Mac sidebar tile and
    /// its Overview card.
    public static let symbolName = "checklist"

    /// Its tabs on the phone and, in the same order, the segments in the
    /// Mac's toolbar. The first is where the module opens.
    public static let sections = [
        ModuleSection("week", title: "Week", systemImage: "calendar"),
        ModuleSection("someday", title: "At Some Point", systemImage: "tray"),
    ]

    /// No SwiftData models: To-Do was built on Core Data from the start so a
    /// list can be shared with a partner. See `TodoModel`.
    ///
    /// `context` and `container` are the module's own store, built in
    /// `BhavikApp.init()` — re-scoped onto the standard keys here so every
    /// view below reads `@Environment(\.managedObjectContext)` and
    /// `\.todoPersistentContainer`, exactly as Finance does.
    ///
    /// `section` is the Mac sidebar's selection, which picks the section in
    /// place of the section pill; leave it nil on the phone.
    @MainActor
    public static func rootView(
        context: NSManagedObjectContext,
        container: NSPersistentCloudKitContainer,
        section: Binding<String>? = nil
    ) -> some View {
        TodoRootView(section: section)
            .environment(\.managedObjectContext, context)
            .environment(\.todoPersistentContainer, container)
    }
}
