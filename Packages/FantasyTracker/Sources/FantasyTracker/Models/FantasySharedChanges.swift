import Core
import CoreData
import Foundation

public extension FantasyTrackerModule {
    /// Fantasy's wording for Core's shared-change notifications — see
    /// `SharedChangeNotifier`, which `BhavikApp` hands this to. The root is
    /// always the league.
    static func describeSharedChange(_ object: NSManagedObject, _ change: SharedObjectChange) -> SharedChangeDescription? {
        switch object {
        case let league as SharedFantasyLeague:
            // It changes whenever a season or a person is added, which would
            // make one piece of news into two.
            if isOnly(change, ["managers", "seasons"]) { return nil }
            return description(league, change.kind == .inserted ? "shared \(named(league))" : "updated \(named(league))")

        case let manager as SharedFantasyManager:
            guard let league = manager.league else { return nil }
            let name = SeasonLedger.name(manager)
            switch change.kind {
            case .inserted: return description(league, "added \(name) to the league")
            case .deleted: return description(league, "removed \(name) from the league")
            case .updated:
                // Playing a season isn't a change to the person, and another
                // spelling of their name isn't news.
                guard !isOnly(change, ["league", "memberships", "results", "aliasesEncoded"]) else { return nil }
                return description(league, "changed a name to \(name)")
            }

        case let season as SharedFantasySeason:
            guard let league = season.league else { return nil }
            switch change.kind {
            case .inserted: return description(league, "added the \(season.year) season")
            case .deleted: return description(league, "deleted the \(season.year) season")
            case .updated:
                guard !isOnly(change, ["league", "members", "results"]) else { return nil }
                return description(league, "edited the \(season.year) season")
            }

        case let member as SharedFantasyMember:
            guard let season = member.season, let league = season.league else { return nil }
            let name = SeasonLedger.name(member.manager)
            switch change.kind {
            case .inserted: return description(league, "added \(name) to \(season.year)")
            case .deleted: return description(league, "took \(name) out of \(season.year)")
            case .updated:
                if change.updatedProperties.contains("buyInPaidAt") {
                    return description(league, "marked \(name)'s \(season.year) buy-in as \(member.buyInPaidAt == nil ? "unpaid" : "paid")")
                }
                guard change.updatedProperties.contains("draftPosition") else { return nil }
                return description(league, "changed the \(season.year) draft order")
            }

        case let result as SharedFantasyResult:
            guard let season = result.season, let league = season.league else { return nil }
            let name = SeasonLedger.name(result.manager)
            let prize = switch result.slot {
            case .week(let week): "week \(week)"
            case .runnerUp: "\(season.year) runner-up"
            case .champion: "\(season.year) champion"
            }
            switch change.kind {
            case .inserted:
                return description(league, result.slot.week == nil ? "made \(name) the \(prize)" : "made \(name) the \(prize) winner")
            case .deleted:
                return description(league, "removed \(name) as the \(prize)\(result.slot.week == nil ? "" : " winner")")
            case .updated:
                if change.updatedProperties.contains("paidOutAt") {
                    return description(league, "marked \(name)'s \(prize) prize as \(result.paidOutAt == nil ? "unpaid" : "paid")")
                }
                guard change.updatedProperties.contains("amountCents") else { return nil }
                return description(league, "changed \(name)'s \(prize) prize")
            }

        default:
            return nil
        }
    }

    private static func isOnly(_ change: SharedObjectChange, _ properties: Set<String>) -> Bool {
        change.kind == .updated && !change.updatedProperties.isEmpty && change.updatedProperties.isSubset(of: properties)
    }

    private static func description(_ league: SharedFantasyLeague, _ action: String) -> SharedChangeDescription {
        SharedChangeDescription(rootID: league.objectID, rootTitle: named(league), action: action)
    }

    private static func named(_ league: SharedFantasyLeague) -> String {
        SeasonDraft.name(league.name) ?? SharedFantasyLeague.defaultName
    }
}
