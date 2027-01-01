import Core
import CoreData
import SwiftUI

/// Every season but the latest, newest first.
struct PastSeasonsScreen: View {
    @Environment(\.moduleLayout) private var layout

    private var fetch = FantasyFetch()
    @State private var opened: SharedFantasySeason?

    var body: some View {
        let past = Array(fetch.seasons.dropFirst())
        NavigationStack {
            Group {
                if past.isEmpty {
                    ContentUnavailableView {
                        Label("No past seasons", systemImage: "clock.arrow.circlepath")
                    } description: {
                        Text("A season moves here once there's a newer one.")
                    }
                    .scrollsForRefresh()
                } else if layout == .sidebar {
                    MacPastSeasons(seasons: past.map(SeasonLedger.init)) { id in
                        opened = past.first { $0.uri == id }
                    }
                } else {
                    List(past) { season in
                        NavigationLink {
                            SeasonPage(season: season, leagues: fetch.leagues) {}
                        } label: {
                            PastSeasonRow(ledger: SeasonLedger(season))
                        }
                    }
                }
            }
            .refreshesFromCloud()
            .navigationTitle("Past Seasons")
            .navigationDestination(item: $opened) { season in
                SeasonPage(season: season, leagues: fetch.leagues) {}
            }
            .debugOpensFirstItem { opened = past.first }
        }
    }
}

private struct PastSeasonRow: View {
    let ledger: SeasonLedger

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(String(ledger.year))
                    .fontWeight(.semibold)
                    .monospacedDigit()
                Text([counted(ledger.members.count, "member"), ledger.pot.map { "\(FantasyMoney.text($0)) pot" }].compactMap(\.self).joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if ledger.champions.isEmpty {
                Text("No champion")
                    .foregroundStyle(.secondary)
            } else {
                Label(ledger.champions.map(\.name).formatted(.list(type: .and)), systemImage: "trophy.fill")
                    .labelStyle(ChampionLabel())
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

/// The trophy in the accent, the name beside it.
private struct ChampionLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon
                .foregroundStyle(FantasyTrackerModule.accent.color)
                .imageScale(.small)
            configuration.title
        }
    }
}

/// The Mac's: a row per season, opened by double-click or Return.
private struct MacPastSeasons: View {
    let seasons: [SeasonLedger]
    let open: (String) -> Void

    @State private var sortOrder = [KeyPathComparator(\SeasonLedger.year, order: .reverse)]
    @State private var selection: SeasonLedger.ID?

    var body: some View {
        Table(seasons.sorted(using: sortOrder), selection: $selection, sortOrder: $sortOrder) {
            TableColumn("Season", value: \.year) { Text(String($0.year)).monospacedDigit() }
                .width(min: 60, ideal: 80)
            TableColumn("Champion", value: \.championNames) { season in
                if season.champions.isEmpty {
                    Text("Not decided").foregroundStyle(.secondary)
                } else {
                    Label(season.championNames, systemImage: "trophy.fill")
                        .labelStyle(ChampionLabel())
                }
            }
            .width(min: 120, ideal: 180)
            TableColumn("Runner-up", value: \.runnerUpNames)
                .width(min: 100, ideal: 140)
            TableColumn("Members", value: \.members.count) { Text($0.members.count.formatted()).monospacedDigit() }
                .width(min: 70, ideal: 80)
                .alignment(.numeric)
            TableColumn("Pot", value: \.potSortKey) { season in
                Text(season.pot.map { FantasyMoney.text($0) } ?? "Not known")
                    .monospacedDigit()
                    .foregroundStyle(season.pot == nil ? .secondary : .primary)
            }
            .width(min: 80, ideal: 100)
            .alignment(.numeric)
        }
        .tableRowBackgroundsPlain()
        .contextMenu(forSelectionType: SeasonLedger.ID.self) { _ in
        } primaryAction: { ids in
            if let id = ids.first { open(id) }
        }
    }
}

private extension SeasonLedger {
    var championNames: String { champions.map(\.name).formatted(.list(type: .and)) }
    var runnerUpNames: String { runnersUp.map(\.name).formatted(.list(type: .and)) }
    /// Not known sorts below every pot there is.
    var potSortKey: Int { pot ?? -1 }
}
