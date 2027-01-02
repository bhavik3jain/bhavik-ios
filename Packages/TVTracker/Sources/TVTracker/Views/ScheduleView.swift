import Core
import SwiftData
import SwiftUI

struct ScheduleView: View {
    // The unwatched episodes in one fetch rather than each show's
    // `episodes`, whose faults cost a SQLite round trip apiece — see
    // `Schedule`.
    @Query(filter: Schedule.unwatched) private var episodes: [Episode]
    @Environment(\.modelContext) private var modelContext
    @Environment(CloudSyncMonitor.self) private var syncMonitor: CloudSyncMonitor?
    @ObservedObject private var alerts = EpisodeAlertStore.shared
    @Environment(\.moduleLayout) private var layout

    private var ready: [ScheduledEpisode] { Schedule.readyToWatch(episodes: episodes) }
    private var upcoming: [ScheduledEpisode] { Schedule.upcoming(episodes: episodes) }

    var body: some View {
        NavigationStack {
            Group {
                if ready.isEmpty, upcoming.isEmpty, layout == .tabs {
                    // A scroll view, so the pull below reaches it: a new
                    // season is exactly what an empty Up Next is waiting for.
                    CardPage {
                        EmptyStateCard("All caught up", message: "Episodes you haven't watched yet, and the next ones due to air, show up here.")
                    }
                } else if ready.isEmpty && upcoming.isEmpty {
                    ContentUnavailableView(
                        "Nothing queued",
                        systemImage: "calendar",
                        description: Text("Episodes you haven't watched yet, and the next ones due to air, show up here.")
                    )
                    // So the pull below reaches it: a new season is exactly
                    // what an empty Up Next is waiting for.
                    .scrollsForRefresh()
                } else {
                    ModuleList {
                        if layout == .tabs, !ready.isEmpty {
                            Section {
                                ReadyCard(ready: ready.count, upcoming: upcoming.count)
                                    .listRowInsets(EdgeInsets())
                                    .listRowBackground(Color.clear)
                            }
                        }

                        if !upcoming.isEmpty, !alerts.preferences.isEnabled, !alerts.preferences.hasDismissedOffer {
                            Section {
                                EpisodeAlertOfferCard()
                            }
                        }

                        if !ready.isEmpty {
                            Section {
                                ForEach(ready) { item in
                                    ScheduleRow(item: item, isAired: true)
                                }
                            } header: {
                                Text("Ready to watch")
                            } footer: {
                                if layout == .sidebar {
                                    Text("^[\(ready.count) episode](inflect: true) aired and waiting.")
                                }
                            }
                        }

                        if !upcoming.isEmpty {
                            Section("Coming up") {
                                ForEach(upcoming) { item in
                                    ScheduleRow(item: item, isAired: false)
                                }
                            }
                        }
                    }
                    .phonePage()
                }
            }
            // Newly announced episodes and moved air dates from TMDB, for the
            // shows due a look (`TVEpisodeRefresher`), then the alerts.
            .refreshable { await TVEpisodeAlerts.refreshAndReschedule(context: modelContext, syncMonitor: syncMonitor) }
            .navigationTitle("Up Next")
            .moduleScreen()
            // Its alerts card sends people to TV Settings for the time and
            // the shows, and Settings stopped being a tab when Lists came.
            .toolbar { TVSettingsToolbarLink(layout: layout) }
        }
    }
}

/// How much there is to watch, on the phone's navy card.
private struct ReadyCard: View {
    let ready: Int
    let upcoming: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(counted(ready, "episode")) to watch")
                .lookFont(28, .semibold, tracking: -0.7, relativeTo: .title)
                .foregroundStyle(Look.Tone.navy.ink)
            if upcoming > 0 {
                Text("\(upcoming) more coming up")
                    .lookFont(15, relativeTo: .subheadline)
                    .foregroundStyle(Look.Tone.navy.secondary)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .navyCard()
        .accessibilityElement(children: .combine)
    }
}

private struct ScheduleRow: View {
    let item: ScheduledEpisode
    let isAired: Bool
    @Environment(\.moduleLayout) private var layout

    var body: some View {
        if layout == .tabs {
            HStack(spacing: 14) {
                PosterView(path: item.posterPath, width: 40)
                RowText(item.showName, detail: "\(item.code)\(item.episodeName.isEmpty ? "" : " · \(item.episodeName)")")
                if let airDate = item.airDate {
                    Text(airDate, format: .dateTime.month().day())
                        .lookFont(15, relativeTo: .subheadline)
                        .foregroundStyle(Look.secondary)
                        .monospacedDigit()
                }
            }
            .padding(.vertical, 2)
            .accessibilityElement(children: .combine)
        } else {
            sidebarRow
        }
    }

    private var sidebarRow: some View {
        HStack(spacing: 12) {
            PosterView(path: item.posterPath, width: 38)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.showName)
                    .fontWeight(.semibold)
                Text("\(item.code)\(item.episodeName.isEmpty ? "" : " · \(item.episodeName)")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if let airDate = item.airDate {
                Text(airDate, format: .dateTime.month().day())
                    .font(.caption)
                    .foregroundStyle(isAired ? AnyShapeStyle(.moduleAccent) : AnyShapeStyle(.secondary))
                    .monospacedDigit()
            }
        }
    }
}
