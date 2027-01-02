import Core
import SwiftData
import SwiftUI

struct GymRootView: View {
    @Environment(\.modelContext) private var modelContext

    /// The Mac sidebar's own selection when it picks the section; nil on the
    /// phone, where the section pill's selection below does.
    var section: Binding<String>?
    @State private var ownSection = GymTrackerModule.sections[0].id

    var body: some View {
        ModuleTabView(selection: section ?? $ownSection, sections: GymTrackerModule.sections) { section in
            switch section.id {
            case "exercises": ExercisesListView()
            case "progress": ProgressOverviewView()
            default: WorkoutsListView()
            }
        }
        .moduleTint()
        .task {
            ExerciseSeed.seedIfNeeded(context: modelContext)
            #if DEBUG
            if GymDebugSeed.isRequested { GymDebugSeed.run(context: modelContext) }
            #endif
        }
    }
}
