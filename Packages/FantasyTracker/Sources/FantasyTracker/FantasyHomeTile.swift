import Core
import CoreData
import SwiftUI

public extension FantasyTrackerModule {
    /// Fantasy on the home screen: who's won the most weeks, and what's owed.
    @MainActor
    static func homeTile(seasons: [SharedFantasySeason], asOf now: Date) -> HomeTile {
        FantasyTile.make(SeasonLedger.all(seasons), asOf: now)
    }

    /// Whether there's a league of theirs to add to, and not just one they may
    /// look at.
    @MainActor
    static func canAdd(context: NSManagedObjectContext, container: NSPersistentCloudKitContainer) -> Bool {
        FantasyTracker.canAdd(to: (try? context.fetch(SharedFantasyLeague.fetchRequest())) ?? [], in: container)
    }

    /// A new season on its own, over whatever's on screen.
    @MainActor
    static func addView(seasons: [SharedFantasySeason], context: NSManagedObjectContext, container: NSPersistentCloudKitContainer) -> some View {
        SeasonEditorView(season: nil, last: SeasonLedger.all(seasons).max { $0.year < $1.year }) { _ in }
            .environment(\.managedObjectContext, context)
            .environment(\.fantasyPersistentContainer, container)
    }
}

enum FantasyTile {
    /// The three who've won the most weeks, each against the first.
    static func rows(_ glance: FantasyGlance) -> [HomeTile.Leader] {
        let leaders = glance.leaders.prefix(3)
        return leaders.map {
            HomeTile.Leader(id: $0.id, $0.name, value: counted($0.wins, "win"), fraction: Double($0.wins) / Double(max(leaders.first?.wins ?? 1, 1)))
        }
    }

    static func make(_ seasons: [SeasonLedger], asOf now: Date) -> HomeTile {
        let glance = FantasyGlance(seasons, asOf: now)
        guard let season = glance.season else {
            return .prompt(.unused, name: "Fantasy", title: "No seasons yet", message: "Who won each week, and who’s been paid", button: "Add a season", shortButton: "Add", fact: "No seasons yet")
        }
        let name = "\(String(season.year)) season"
        let owed = season.owed.reduce(0) { $0 + $1.total }
        let owedText = owed > 0 ? "\(FantasyMoney.text(owed)) to pay out" : ""
        let leaders = glance.leaders.prefix(3)
        guard let first = leaders.first else {
            let status = season.statusText(asOf: now)
            let text = status.prefix(1).uppercased() + status.dropFirst()
            return .prompt(.quiet, name: "Fantasy", title: "\(name)", message: text, smallMessage: text, button: "Open the season", shortButton: "Open", action: .open, fact: name)
        }
        let rows = rows(glance)
        // Two people level at the top: neither of them leads.
        let isTied = leaders.count > 1 && leaders[1].wins == first.wins
        let lead = isTied ? "\(first.name) and \(leaders.count { $0.wins == first.wins } > 2 ? "others" : leaders[1].name) lead" : "\(first.name) leads"
        return HomeTile(
            owed > 0 || season.champions.isEmpty ? .active : .quiet,
            top: .init(eyebrow: "Fantasy, \(name)", aside: owedText, detail: .leaders(rows)),
            small: .init(eyebrow: "Fantasy", detail: .leaders(rows, footer: owedText)),
            wide: .init(detail: .rows([
                .init(isTied ? lead : "\(lead) the league", counted(first.wins, "win")),
                owed > 0 ? .init("To pay out", FantasyMoney.text(owed)) : .init("Fantasy", name),
            ])),
            fact: lead
        )
    }
}
