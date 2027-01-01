import Core
import CoreData
import SwiftUI

struct FantasyRootView: View {
    /// The module's own Core Data context — set by `FantasyTrackerModule.rootView(context:container:)`.
    @Environment(\.managedObjectContext) private var context
    @Environment(\.fantasyPersistentContainer) private var container

    /// The Mac sidebar's own selection when it picks the section; nil on the
    /// phone, where the tab bar's selection below does.
    var section: Binding<String>?
    @State private var ownSection = FantasyTrackerModule.sections[0].id

    var body: some View {
        ModuleTabView(selection: section ?? $ownSection, sections: FantasyTrackerModule.sections) { section in
            switch section.id {
            case "history": PastSeasonsScreen()
            case "records": RecordsScreen()
            default: SeasonScreen()
            }
        }
        .tint(FantasyTrackerModule.accent.color)
        #if DEBUG
        .task {
            guard FantasyDebugSeed.isRequested else { return }
            // Waits for iCloud like the other seeders do, so a seeded second
            // device doesn't make a league of its own before the first
            // device's has arrived.
            guard await CloudKitImportGate.waitForFirstImport(of: container) else { return }
            FantasyDebugSeed.run(context: context, container: container)
        }
        #endif
    }
}

/// Everything a Fantasy screen reads. All five kinds are fetched, not only the
/// seasons: ticking off a payout changes a result and leaves its season alone,
/// so a screen that fetched seasons alone never noticed.
@MainActor
struct FantasyFetch: DynamicProperty {
    @FetchRequest(sortDescriptors: [
        NSSortDescriptor(keyPath: \SharedFantasySeason.year, ascending: false),
        NSSortDescriptor(keyPath: \SharedFantasySeason.createdAt, ascending: false),
    ])
    private var seasonResults: FetchedResults<SharedFantasySeason>
    @FetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \SharedFantasyManager.name, ascending: true)])
    private var managerResults: FetchedResults<SharedFantasyManager>
    @FetchRequest(sortDescriptors: []) private var memberResults: FetchedResults<SharedFantasyMember>
    @FetchRequest(sortDescriptors: []) private var winResults: FetchedResults<SharedFantasyResult>
    @FetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \SharedFantasyLeague.createdAt, ascending: true)])
    private var leagueResults: FetchedResults<SharedFantasyLeague>

    init() {}

    /// Newest first.
    var seasons: [SharedFantasySeason] { seasonResults.filter { !$0.isGone } }
    var managers: [SharedFantasyManager] { managerResults.filter { !$0.isGone } }
    var leagues: [SharedFantasyLeague] { leagueResults.filter { !$0.isGone } }

    var records: FantasyRecords {
        FantasyRecords(seasons.map(SeasonLedger.init), everyone: managers.map { ($0.uri, SeasonLedger.name($0)) })
    }
}
