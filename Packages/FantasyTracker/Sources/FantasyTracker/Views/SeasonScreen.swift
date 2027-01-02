import Core
import CoreData
import SwiftUI

/// The latest season, or whichever year is picked from the menu.
struct SeasonScreen: View {
    @Environment(\.fantasyPersistentContainer) private var container
    @Environment(\.moduleLayout) private var layout

    private var fetch = FantasyFetch()
    /// The season picked; nil follows the latest.
    @State private var picked: NSManagedObjectID?
    @State private var isAdding = false
    @State private var isImporting = false

    var body: some View {
        let seasons = fetch.seasons
        let canAdd = canAdd(to: fetch.leagues, in: container)
        NavigationStack {
            Group {
                if let season = seasons.first(where: { $0.objectID == picked }) ?? seasons.first {
                    SeasonPage(season: season, leagues: fetch.leagues) {
                        actions(canAdd: canAdd)
                    }
                    .id(season.objectID)
                    .toolbar {
                        if seasons.count > 1 {
                            BarItem { yearMenu(seasons, current: season) }
                        }
                    }
                } else {
                    empty(canAdd: canAdd)
                }
            }
            .refreshesFromCloud()
            .moduleScreen()
        }
        .sheet(isPresented: $isAdding) {
            SeasonEditorView(season: nil, last: seasons.first.map(SeasonLedger.init)) { picked = $0.objectID }
        }
        .sheet(isPresented: $isImporting) {
            // Back to the latest, which may be one that just came in.
            ImportNotesView { picked = nil }
        }
    }

    private func yearMenu(_ seasons: [SharedFantasySeason], current: SharedFantasySeason) -> some View {
        Menu {
            Picker("Season", selection: Binding { current.objectID } set: { picked = $0 }) {
                ForEach(seasons) { season in
                    Text(String(season.year)).tag(season.objectID)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Label("Choose Season", systemImage: "calendar")
        }
        .help("Choose Season")
    }

    @ViewBuilder
    private func actions(canAdd: Bool) -> some View {
        if canAdd {
            Divider()
            Button("New Season", systemImage: "plus") { isAdding = true }
            Button("Import from Notes", systemImage: "square.and.arrow.down") { isImporting = true }
        }
        Divider()
        ShareLeagueButton()
    }

    private func empty(canAdd: Bool) -> some View {
        ModuleEmpty("No seasons", systemImage: "football", message: "Keep track of who's in, who won each week and who's been paid.") {
            if canAdd {
                Button("New Season") { isAdding = true }
                    .modulePrimaryAction()
                Button("Import from Notes") { isImporting = true }
            }
        }
        .scrollsForRefresh()
        .navigationTitle("Fantasy")
        .toolbar {
            BarItem {
                Menu {
                    ShareLeagueButton()
                } label: {
                    Label("More", systemImage: layout.moreSymbol)
                }
            }
        }
    }
}
