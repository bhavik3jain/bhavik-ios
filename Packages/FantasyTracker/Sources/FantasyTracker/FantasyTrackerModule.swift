import Core
import CoreData
import SwiftUI

public enum FantasyTrackerModule {
    /// Football leather. Two of them, because the brown that reads on white
    /// is lost on black.
    public static let accent = ModuleAccent(
        name: "Fantasy",
        color: Color(light: Color(hex: 0x7B4A26), dark: Color(hex: 0xB0743F))
    )

    /// The white-on-accent symbol on the hub row, the Mac sidebar tile and
    /// its Overview card.
    public static let symbolName = "football.fill"

    /// Its tabs on the phone and, in the same order, the segments in the
    /// Mac's toolbar. The first is where the module opens.
    public static let sections = [
        ModuleSection("season", title: "Season", systemImage: "football"),
        ModuleSection("history", title: "Past Seasons", systemImage: "clock.arrow.circlepath"),
        ModuleSection("records", title: "Records", systemImage: "trophy"),
    ]

    /// No SwiftData models: Fantasy was built on Core Data from the start so
    /// a league can be shared. See `FantasyModel`.
    ///
    /// `context` and `container` are the module's own store, built in
    /// `BhavikApp.init()` — re-scoped onto the standard keys here so every
    /// view below reads `@Environment(\.managedObjectContext)` and
    /// `\.fantasyPersistentContainer`, exactly as Finance does.
    ///
    /// `section` is the Mac sidebar's selection, which picks the section in
    /// place of the section pill; leave it nil on the phone.
    @MainActor
    public static func rootView(
        context: NSManagedObjectContext,
        container: NSPersistentCloudKitContainer,
        section: Binding<String>? = nil
    ) -> some View {
        FantasyRootView(section: section)
            .environment(\.managedObjectContext, context)
            .environment(\.fantasyPersistentContainer, container)
    }
}
