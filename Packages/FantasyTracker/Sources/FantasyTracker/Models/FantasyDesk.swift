import Core
import CoreData
import Foundation

/// Everything that can be done to a league. Each of these saves, and one that
/// changes nothing writes nothing: a save is an upload, and an iCloud alert to
/// whoever the league is shared with.
///
/// People are named by `personID`, not by object, because two devices can each
/// have written the same member or win: what's shown is one, and a change goes
/// to every copy, or the one left behind would undo it.
@MainActor
struct FantasyDesk {
    let context: NSManagedObjectContext
    let container: NSPersistentCloudKitContainer?

    // MARK: - Seasons

    @discardableResult
    func addSeason(_ draft: SeasonDraft, asOf now: Date = .now, locale: Locale = .current) -> SharedFantasySeason {
        let league = FantasyLeagueResolver.forWriting(in: context, container: container)
        let season = SharedFantasySeason(year: draft.year, league: league, asOf: now)
        season.buyIn = FantasyMoney.parse(draft.buyIn, locale: locale)
        season.weeklyPrize = FantasyMoney.parse(draft.weeklyPrize, locale: locale)
        season.runnerUpPrize = FantasyMoney.parse(draft.runnerUpPrize, locale: locale)
        season.weekCount = Int16(clamping: draft.weekCount)
        season.draftDate = draft.hasDraft ? draft.draftDate : nil
        season.draftOrderNote = Self.trimmed(draft.orderNote)
        season.leagueLink = Self.trimmed(draft.link)
        season.notes = Self.trimmed(draft.notes)
        for member in draft.members {
            SharedFantasyMember(manager: manager(for: member, in: league, asOf: now), season: season).position = member.position
        }
        save()
        return season
    }

    /// Writes only what was changed in the editor. Writing back the rest would
    /// undo what somebody else changed while it was open.
    func apply(_ draft: SeasonDraft, over original: SeasonDraft, to season: SharedFantasySeason, asOf now: Date = .now, locale: Locale = .current) {
        guard isEditable(season), let league = season.league else { return }
        if draft.year != original.year { season.year = Int16(clamping: draft.year) }
        if draft.buyIn != original.buyIn { season.buyIn = FantasyMoney.parse(draft.buyIn, locale: locale) }
        if draft.weeklyPrize != original.weeklyPrize { season.weeklyPrize = FantasyMoney.parse(draft.weeklyPrize, locale: locale) }
        if draft.runnerUpPrize != original.runnerUpPrize { season.runnerUpPrize = FantasyMoney.parse(draft.runnerUpPrize, locale: locale) }
        if draft.weekCount != original.weekCount { season.weekCount = Int16(clamping: draft.weekCount) }
        if (draft.hasDraft, draft.draftDate) != (original.hasDraft, original.draftDate) {
            season.draftDate = draft.hasDraft ? draft.draftDate : nil
        }
        if draft.orderNote != original.orderNote { season.draftOrderNote = Self.trimmed(draft.orderNote) }
        if draft.link != original.link { season.leagueLink = Self.trimmed(draft.link) }
        if draft.notes != original.notes { season.notes = Self.trimmed(draft.notes) }

        let kept = Set(draft.members.map(\.id))
        let winners = Set(season.livingResults.map(\.personID))
        for member in original.members where !kept.contains(member.id) && !winners.contains(member.id) {
            for copy in copies(of: member.id, in: season) { context.delete(copy) }
        }
        let before = Dictionary(original.members.map { ($0.id, $0.position) }, uniquingKeysWith: { first, _ in first })
        for member in draft.members {
            guard let position = before[member.id] else {
                // Somebody else may have added them meanwhile.
                guard copies(of: member.id, in: season).isEmpty else { continue }
                SharedFantasyMember(manager: manager(for: member, in: league, asOf: now), season: season).position = member.position
                continue
            }
            if position != member.position {
                for copy in copies(of: member.id, in: season) { copy.position = member.position }
            }
        }
        save()
    }

    func delete(_ season: SharedFantasySeason) {
        guard isEditable(season) else { return }
        context.delete(season)
        save()
    }

    // MARK: - Buy-ins

    func toggleBuyIn(of personID: String, in season: SharedFantasySeason, asOf now: Date = .now) {
        guard isEditable(season) else { return }
        let copies = copies(of: personID, in: season)
        let isPaid = copies.contains { $0.buyInPaidAt != nil }
        for copy in copies { copy.buyInPaidAt = isPaid ? nil : now }
        save()
    }

    // MARK: - Winners

    /// Makes `personIDs` the winners of `slot`, more than one being a tie.
    /// Somebody who already was keeps their record, and whether it's paid.
    func setWinners(_ personIDs: Set<String>, of slot: FantasySlot, in season: SharedFantasySeason, asOf now: Date = .now) {
        guard isEditable(season) else { return }
        let standing = season.livingResults.filter { $0.slot == slot }
        for result in standing where !personIDs.contains(result.personID) { context.delete(result) }
        for id in personIDs.subtracting(standing.map(\.personID)) {
            guard let manager = manager(id, in: season.league) else { continue }
            _ = SharedFantasyResult(slot, manager: manager, season: season, asOf: now)
        }
        save()
    }

    func togglePaidOut(_ award: SeasonLedger.Award, in season: SharedFantasySeason, asOf now: Date = .now) {
        guard isEditable(season) else { return }
        for copy in copies(of: award, in: season) { copy.paidOutAt = award.isPaid ? nil : now }
        save()
    }

    /// Everything one person is still owed this season, in one save.
    func markAllPaid(_ owed: SeasonLedger.Owed, in season: SharedFantasySeason, asOf now: Date = .now) {
        guard isEditable(season) else { return }
        for award in owed.awards {
            for copy in copies(of: award, in: season) where copy.paidOutAt == nil { copy.paidOutAt = now }
        }
        save()
    }

    /// nil goes back to the usual prize.
    func setAmount(_ cents: Int?, for award: SeasonLedger.Award, in season: SharedFantasySeason) {
        guard isEditable(season) else { return }
        for copy in copies(of: award, in: season) where copy.amount != cents { copy.amount = cents }
        save()
    }

    // MARK: - People

    /// The old name stays known, so a note written with it still finds them.
    func rename(_ manager: SharedFantasyManager, to typed: String) {
        guard isEditable(manager), let name = SeasonDraft.name(typed), name != manager.name else { return }
        let old = manager.name
        manager.name = name
        manager.learn([old])
        save()
    }

    /// Makes `other` the same person as `manager`: their seasons and wins move
    /// over, their name is remembered, and they're gone. Only within a league,
    /// since Core Data can't relate objects across stores.
    @discardableResult
    func merge(_ other: SharedFantasyManager, into manager: SharedFantasyManager) -> Bool {
        guard other != manager, isEditable(manager), isEditable(other), other.league == manager.league else { return false }
        for member in other.memberships ?? [] where !member.isGone { member.manager = manager }
        for result in other.results ?? [] where !result.isGone { result.manager = manager }
        manager.learn([other.name] + other.aliases)
        context.delete(other)
        save()
        return true
    }

    /// The seasons both are in, a sign that they're two people after all.
    func sharedYears(_ one: SharedFantasyManager, _ other: SharedFantasyManager) -> [Int] {
        func years(_ manager: SharedFantasyManager) -> Set<Int> {
            guard !manager.isGone else { return [] }
            return Set((manager.memberships ?? []).filter { !$0.isGone }.compactMap { $0.season.map { Int($0.year) } })
        }
        return years(one).intersection(years(other)).sorted()
    }

    @discardableResult
    func delete(_ manager: SharedFantasyManager) -> Bool {
        guard isEditable(manager), !manager.hasPlayed else { return false }
        context.delete(manager)
        save()
        return true
    }

    // MARK: - Pieces

    func isEditable(_ object: NSManagedObject) -> Bool {
        !object.isGone && canEdit(object, in: container)
    }

    func manager(_ personID: String, in league: SharedFantasyLeague?) -> SharedFantasyManager? {
        league?.managers?.first { !$0.isGone && $0.uri == personID }
    }

    private func manager(for member: SeasonDraft.Member, in league: SharedFantasyLeague, asOf now: Date) -> SharedFantasyManager {
        if let known = manager(member.id, in: league) { return known }
        // Somebody new, or a season copied out of another league, whose people
        // can't be used here.
        let key = FantasyNames.key(member.name)
        if let namesake = league.managers?.first(where: { !$0.isGone && FantasyNames.key($0.name) == key }) { return namesake }
        return addManager(member.name, to: league, asOf: now)
    }

    func addManager(_ name: String, to league: SharedFantasyLeague, asOf now: Date) -> SharedFantasyManager {
        let manager = SharedFantasyManager(name: name, league: league, asOf: now)
        // A person is known by their URI, which would otherwise change on save.
        try? context.obtainPermanentIDs(for: [manager])
        return manager
    }

    private func copies(of personID: String, in season: SharedFantasySeason) -> [SharedFantasyMember] {
        season.livingMembers.filter { $0.personID == personID }
    }

    private func copies(of award: SeasonLedger.Award, in season: SharedFantasySeason) -> [SharedFantasyResult] {
        season.livingResults.filter { $0.slot == award.slot && $0.personID == award.personID }
    }

    private static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    func save() { try? context.saveIfNeeded() }
}
