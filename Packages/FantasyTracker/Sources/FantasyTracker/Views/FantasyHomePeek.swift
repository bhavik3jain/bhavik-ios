import Core
import SwiftUI

public extension FantasyTrackerModule {
    /// What long-pressing Fantasy on the home screen shows: who's won the
    /// most weeks this season, and what's still to pay out.
    @MainActor
    static func homePeek(seasons: [SharedFantasySeason], asOf now: Date = .now) -> some View {
        FantasyHomePeek(glance: FantasyGlance(SeasonLedger.all(seasons), asOf: now))
    }

    /// The home screen's one-line summary: "2026 · Week 9 winner needed".
    static func homeDetail(seasons: [SharedFantasySeason], asOf now: Date = .now) -> String {
        FantasyGlance(SeasonLedger.all(seasons), asOf: now).homeDetail
    }
}

struct FantasyHomePeek: View {
    let glance: FantasyGlance

    var body: some View {
        ModulePeekCard(
            accent: FantasyTrackerModule.accent,
            icon: FantasyTrackerModule.symbolName,
            subtitle: glance.season == nil ? "" : glance.homeDetail
        ) {
            if let season = glance.season {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(glance.leaders.prefix(3)) { leader in
                        PeekRow(leader.name, value: counted(leader.wins, "win"))
                    }
                    if glance.leaders.isEmpty { PeekEmpty("No winners yet.") }
                    if !season.owed.isEmpty {
                        PeekRow("To pay out", detail: season.owed.map(\.name).formatted(.list(type: .and)), value: owed(season), tint: .orange)
                    }
                }
            } else {
                PeekEmpty("No seasons yet.")
            }
        }
    }

    private func owed(_ season: SeasonLedger) -> String {
        let total = season.owed.reduce(0) { $0 + $1.total }
        return total == 0 ? "" : FantasyMoney.text(total)
    }
}
