import SwiftData
import Core
import SwiftUI

struct WatchingListView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Show.addedAt, order: .reverse) private var shows: [Show]
    /// What the navy card goes by: see `Schedule` for why not each show's own
    /// episodes.
    @Query(filter: Schedule.unwatched) private var unwatched: [Episode]
    @State private var showingAddShow = false
    @State private var opened: Show?
    @Environment(\.moduleLayout) private var layout

    private var grouped: [(ShowStatus, [Show])] {
        ShowStatus.allCases.compactMap { status in
            let matching = shows.filter { $0.status == status }
            return matching.isEmpty ? nil : (status, matching)
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if layout == .tabs {
                    phone
                } else if shows.isEmpty {
                    ContentUnavailableView {
                        Label("No shows yet", systemImage: "tv")
                    } description: {
                        Text("Add a show to start tracking which episodes you've watched.")
                    } actions: {
                        Button("Add Show") { showingAddShow = true }
                            .modulePrimaryAction()
                    }
                } else {
                    MacShowsGrid(groups: grouped) { modelContext.delete($0) }
                }
            }
            .navigationTitle("Watching")
            .moduleScreen()
            .navigationDestination(item: $opened) { ShowDetailView(show: $0) }
            .toolbar {
                TVSettingsToolbarLink(layout: layout)
                BarItem {
                    Button {
                        showingAddShow = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(isPresented: $showingAddShow) {
                AddShowView()
            }
        }
    }
}

private extension WatchingListView {
    @ViewBuilder
    var phone: some View {
        if shows.isEmpty {
            CardPage {
                EmptyStateCard("No shows yet", message: "Add one to keep track of which episodes you've watched.", button: "Add a show") { showingAddShow = true }
            }
        } else {
            // A `List`, which only builds the rows on screen: each one reads
            // its show's episodes.
            ModuleList {
                if let lead = TVTrackerModule.nextUp(unwatched, asOf: .now)?.0 {
                    Section {
                        HomeTileView(TVTrackerModule.homeTile(shows: shows, unwatched: unwatched, asOf: .now), size: .top, name: lead.name) { action in
                            if case .tick(let id) = action {
                                TVTrackerModule.tick(id, in: unwatched, context: modelContext)
                            } else {
                                opened = lead
                            }
                        }
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                    }
                }
                ForEach(grouped, id: \.0) { status, statusShows in
                    Section(status.displayName) {
                        ForEach(statusShows) { show in
                            NavigationLink {
                                ShowDetailView(show: show)
                            } label: {
                                ShowRow(show: show)
                            }
                        }
                        .onDelete { offsets in
                            for index in offsets {
                                modelContext.delete(statusShows[index])
                            }
                        }
                    }
                }
            }
            .phonePage()
        }
    }
}

private struct ShowRow: View {
    let show: Show

    var body: some View {
        HStack(spacing: 14) {
            PosterView(path: show.posterPath, width: 46)

            VStack(alignment: .leading, spacing: 8) {
                RowText(show.name, detail: [nextText, show.episodeCount > 0 ? "\(show.watchedCount) of \(show.episodeCount)" : ""].filter { !$0.isEmpty }.joined(separator: " · "))
                if show.episodeCount > 0, show.watchedCount > 0, show.watchedCount < show.episodeCount {
                    LookBar(show.progress)
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private var nextText: String {
        guard let next = show.nextUnwatched else { return "" }
        return next.hasAired() ? "Next: \(next.code)" : "Waiting on \(next.code)"
    }
}
