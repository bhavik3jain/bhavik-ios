import Core
import SwiftUI

public extension FantasyTrackerModule {
    /// The Mac Overview's Fantasy card: where the season stands and who's won
    /// the most weeks of it.
    @MainActor
    static func overviewCard(seasons: [SharedFantasySeason], asOf now: Date = .now, open: @escaping () -> Void) -> some View {
        FantasyOverviewCard(glance: FantasyGlance(SeasonLedger.all(seasons), asOf: now), open: open)
    }
}

struct FantasyOverviewCard: View {
    let glance: FantasyGlance
    let open: () -> Void

    var body: some View {
        OverviewCard(accent: FantasyTrackerModule.accent, icon: FantasyTrackerModule.symbolName, open: open) {
            if let season = glance.season {
                VStack(alignment: .leading, spacing: 4) {
                    OverviewValue(String(season.year), unit: season.pot.map { "\(FantasyMoney.text($0)) pot" } ?? "season")
                    OverviewCaption(season.statusText(asOf: glance.now))
                    Spacer(minLength: 6)
                    ForEach(glance.leaders.prefix(3)) { leader in
                        HStack(spacing: 5) {
                            Text(leader.name)
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            Text(counted(leader.wins, "win"))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        .font(.system(size: 12))
                    }
                }
            } else {
                OverviewEmptyState("No seasons yet", message: "Start one, or import the note you keep it in.")
            }
        }
    }
}
