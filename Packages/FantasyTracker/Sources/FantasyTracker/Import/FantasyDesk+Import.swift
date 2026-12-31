import CoreData
import Foundation

extension FantasyDesk {
    /// Reads a note against what's in the league it would be saved to.
    /// Writes nothing, not even the league.
    func plan(for notes: [FantasyNote.Season], choices: [FantasyImportPlan.NameKey: FantasyImportPlan.Choice] = [:]) -> FantasyImportPlan {
        let league = FantasyLeagueResolver.existing(in: context, container: container)
        let managers = (league?.managers ?? []).filter { !$0.isGone }.sorted { ($0.createdAt, $0.uri) < ($1.createdAt, $1.uri) }
        return FantasyImportPlan(
            notes,
            people: managers.map { .init(id: $0.uri, name: $0.name, aliases: $0.aliases) },
            years: Set((league?.seasons ?? []).filter { !$0.isGone }.map { Int($0.year) }),
            choices: choices
        )
    }

    /// Saves the seasons picked out of `plan`, in one go, and says how many
    /// were new. A season that's here already only gets what it's missing:
    /// blanks filled in, members and undecided weeks added, and nothing that
    /// was ticked or changed since undone. So a second import adds nothing.
    @discardableResult
    func importSeasons(_ plan: FantasyImportPlan, selected: Set<Int>, asOf now: Date = .now, calendar: Calendar = .current) -> Int {
        let picked = plan.seasons.filter { selected.contains($0.id) }.sorted { ($0.year, $0.id) < ($1.year, $1.id) }
        guard !picked.isEmpty else { return 0 }
        let league = FantasyLeagueResolver.forWriting(in: context, container: container)
        guard isEditable(league) else { return 0 }

        var managers: [String: SharedFantasyManager] = [:]
        func manager(_ id: String) -> SharedFantasyManager? {
            if let known = managers[id] ?? self.manager(id, in: league) { return known }
            guard let person = plan.person(id) else { return nil }
            let added = addManager(person.name, to: league, asOf: now)
            managers[id] = added
            return added
        }

        var added = 0
        for season in picked {
            let note = season.note
            let paidAt = Self.paidDate(note.year, asOf: now, calendar: calendar)
            let target: SharedFantasySeason
            if let existing = (league.seasons ?? []).filter({ !$0.isGone && Int($0.year) == note.year }).min(by: { $0.createdAt < $1.createdAt }) {
                target = existing
            } else {
                target = SharedFantasySeason(year: note.year, league: league, asOf: now)
                target.weekCount = Int16(clamping: note.weekCount)
                added += 1
            }
            if target.buyIn == nil, let cents = note.buyIn { target.buyIn = cents }
            if target.weeklyPrize == nil, let cents = note.weeklyPrize { target.weeklyPrize = cents }
            if target.runnerUpPrize == nil, let cents = note.runnerUpPrize { target.runnerUpPrize = cents }
            if target.draftDate == nil, let date = note.draftDate { target.draftDate = date }
            if target.draftOrderNote.isEmpty, !note.draftOrderNote.isEmpty { target.draftOrderNote = note.draftOrderNote }
            if target.leagueLink.isEmpty, !note.leagueLink.isEmpty { target.leagueLink = note.leagueLink }
            if target.notes.isEmpty, !note.notes.isEmpty { target.notes = note.notes }

            var playing = Set(target.livingMembers.compactMap(\.manager))
            for member in season.members {
                guard let manager = manager(member.personID), playing.insert(manager).inserted else { continue }
                SharedFantasyMember(manager: manager, season: target).buyInPaidAt = member.isPaid ? paidAt : nil
            }
            let decided = Set(target.livingResults.map(\.slot))
            for win in season.wins where !decided.contains(win.slot) {
                guard let manager = manager(win.personID) else { continue }
                SharedFantasyResult(win.slot, manager: manager, season: target, asOf: now).paidOutAt = win.isPaid ? paidAt : nil
            }
            for (id, names) in season.spellings { manager(id)?.learn(names.sorted()) }
        }
        save()
        return added
    }

    /// A note says that something was paid, never when: the last day of that
    /// year will do, or now for one that isn't over.
    private static func paidDate(_ year: Int, asOf now: Date, calendar: Calendar) -> Date {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let end = gregorian.date(from: DateComponents(year: year, month: 12, day: 31, hour: 12)) ?? now
        return min(end, now)
    }
}
