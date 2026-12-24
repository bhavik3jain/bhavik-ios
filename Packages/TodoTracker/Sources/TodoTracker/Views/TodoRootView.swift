import Core
import CoreData
import SwiftUI

struct TodoRootView: View {
    /// The module's own Core Data context — set by `TodoTrackerModule.rootView(context:container:)`.
    @Environment(\.managedObjectContext) private var context
    @Environment(\.todoPersistentContainer) private var container

    /// The Mac sidebar's own selection when it picks the section; nil on the
    /// phone, where the tab bar's selection below does.
    var section: Binding<String>?
    @State private var ownSection = TodoTrackerModule.sections[0].id

    var body: some View {
        ModuleTabView(selection: section ?? $ownSection, sections: TodoTrackerModule.sections) { section in
            switch section.id {
            case "someday": SomedayScreen()
            default: WeekScreen()
            }
        }
        .tint(TodoTrackerModule.accent.color)
        #if DEBUG
        .task {
            guard TodoDebugSeed.isRequested else { return }
            // Waits for iCloud like the other seeders do, so a seeded second
            // device doesn't make a list of its own before the first device's
            // has arrived.
            guard await CloudKitImportGate.waitForFirstImport(of: container) else { return }
            TodoDebugSeed.run(context: context, container: container)
        }
        #endif
    }
}
