#if DEBUG
import Core
import CoreData
import Foundation

/// Fills a made-up league: three finished seasons and one under way. Debug
/// builds only, only when launched with `-FantasySeed`, and a no-op once any
/// season exists.
public enum FantasyDebugSeed {
    public static var isRequested: Bool {
        UserDefaults.standard.bool(forKey: "FantasySeed")
    }

    /// Who won each week, by their place in `names`; two at once is a tie.
    private struct Year {
        let ago: Int
        let buyIn: Int?
        let weeklyPrize: Int?
        let runnerUpPrize: Int?
        let weeks: [[Int]]
        let runnerUp: Int?
        let champion: Int?
    }

    private static let names = ["Priya", "Omar", "Lucia", "Theo", "Wren", "Dana", "Felix", "Ines", "Tomas", "Gwen"]

    private static let years = [
        // The first year nobody wrote down what it cost.
        Year(ago: 3, buyIn: nil, weeklyPrize: nil, runnerUpPrize: nil,
             weeks: [[0], [1], [4], [4], [2], [7], [9], [1], [5], [0], [3], [6]], runnerUp: 1, champion: 4),
        Year(ago: 2, buyIn: 4000, weeklyPrize: 1200, runnerUpPrize: nil,
             weeks: [[2], [3], [0], [0], [0], [8], [5], [1], [9], [2], [6], [7], [3], [4]], runnerUp: nil, champion: 0),
        Year(ago: 1, buyIn: 6000, weeklyPrize: 1500, runnerUpPrize: 6000,
             weeks: [[6], [6], [1], [5], [3, 9], [8], [2], [4], [0], [7], [1], [1], [5], [2]], runnerUp: 5, champion: 1),
        Year(ago: 0, buyIn: 6000, weeklyPrize: 1500, runnerUpPrize: 6000,
             weeks: [[3], [7], [7], [0], [2, 8], [9], [4], [3]], runnerUp: nil, champion: nil),
    ]

    @MainActor
    public static func run(
        context: NSManagedObjectContext,
        container: NSPersistentCloudKitContainer?,
        asOf now: Date = .now,
        calendar: Calendar = .current
    ) {
        guard ((try? context.count(for: SharedFantasySeason.fetchRequest())) ?? 0) == 0 else { return }

        let desk = FantasyDesk(context: context, container: container)
        let league = FantasyLeagueResolver.forWriting(in: context, container: container)
        let managers = names.map { desk.addManager($0, to: league, asOf: now) }
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        // Before September the season under way is last year's.
        let parts = gregorian.dateComponents([.year, .month], from: now)
        let latest = (parts.year ?? 2026) - ((parts.month ?? 12) < 9 ? 1 : 0)

        for year in years {
            let season = SharedFantasySeason(year: latest - year.ago, league: league, asOf: now)
            season.buyIn = year.buyIn
            season.weeklyPrize = year.weeklyPrize
            season.runnerUpPrize = year.runnerUpPrize
            season.weekCount = Int16(year.champion == nil ? SharedFantasySeason.defaultWeekCount : year.weeks.count)
            season.draftDate = gregorian.date(from: DateComponents(year: latest - year.ago, month: 9, day: 3, hour: 19))
            let isUnderWay = year.ago == 0
            if isUnderWay {
                season.draftOrderNote = "Cards from a shuffled deck, highest picks first."
                season.leagueLink = "https://fantasy.example.com/league"
            }
            for (index, manager) in managers.enumerated() {
                let member = SharedFantasyMember(manager: manager, season: season)
                member.buyInPaidAt = isUnderWay && index > 7 ? nil : now
                if isUnderWay { member.position = (index * 3) % 10 + 1 }
            }
            for (index, winners) in year.weeks.enumerated() {
                for winner in winners {
                    let result = SharedFantasyResult(.week(index + 1), manager: managers[winner], season: season, asOf: now)
                    result.paidOutAt = isUnderWay && index > 5 ? nil : now
                }
            }
            if let runnerUp = year.runnerUp {
                SharedFantasyResult(.runnerUp, manager: managers[runnerUp], season: season, asOf: now).paidOutAt = now
            }
            if let champion = year.champion {
                SharedFantasyResult(.champion, manager: managers[champion], season: season, asOf: now).paidOutAt = now
            }
        }
        desk.save()
    }
}
#endif
