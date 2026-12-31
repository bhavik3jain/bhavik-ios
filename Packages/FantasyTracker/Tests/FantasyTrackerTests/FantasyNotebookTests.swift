import CoreData
import Foundation
import Testing
@testable import FantasyTracker

// The importer against somebody's real league. It's their friends and their
// money, so it's never in this repository, and nothing here prints or expects
// a word of it: point FANTASY_NOTES_FILE at the note. Without one this is a
// named skip.
//
//   TEST_RUNNER_FANTASY_NOTES_FILE=/path/to/notes.txt xcodebuild test -scheme FantasyTracker …
//
// The "TEST_RUNNER_" prefix is how xcodebuild hands a variable to a simulator.

private let notebook: String? = ProcessInfo.processInfo.environment["FANTASY_NOTES_FILE"]
    .flatMap { try? String(contentsOfFile: $0, encoding: .utf8) }

@MainActor
@Test(.enabled(if: notebook != nil, "Set FANTASY_NOTES_FILE to read a real league's note"))
func aRealNoteReadsWhole() throws {
    let text = try #require(notebook)
    let notes = FantasyNote.parse(text)
    #expect(notes.count == 7)
    #expect(Set(notes.map(\.year)).count == 7)
    let sizes = notes.map(\.members.count)
    #expect(sizes == Array(repeating: 10, count: 7))

    let desk = makeDesk()
    let plan = desk.plan(for: notes)
    let missing = plan.links.count { $0.isMissingFromMembers }
    #expect(missing == 0, "Every winner is one of that season's members")
    #expect((10...14).contains(plan.people.count), "Not a new person for every spelling")

    for season in plan.seasons {
        let filled = season.note.rows.reduce(0) { $0 + $1.winners.count }
        let playing = Set(season.members.map(\.personID))
        let resolved = season.wins.count { playing.contains($0.personID) }
        #expect(season.members.count == 10)
        #expect(filled == season.wins.count && filled == resolved)
        #expect(season.ledger.firstUndecidedWeek == nil)
        let disagreements = season.notices.count { $0.contains("table gives") }
        #expect(disagreements == 0)

        let ledger = season.ledger
        guard ledger.hasKnownMoney, !ledger.champions.isEmpty else { continue }
        let paid = ledger.awards.compactMap(\.amount).reduce(0, +)
        #expect(paid == ledger.pot, "Everything paid in is won by somebody")
    }
    let known = plan.seasons.count { $0.ledger.hasKnownMoney }
    #expect(known == 5)
    let kept = notes.count { ($0.notes + $0.draftOrderNote + $0.leagueLink).lowercased().contains("password") }
    #expect(kept == 0)

    #expect(desk.importSeasons(plan, selected: plan.defaultSelection) == 7)
    let again = desk.plan(for: notes)
    #expect(desk.importSeasons(again, selected: Set(again.seasons.map(\.id))) == 0)
    #expect(try desk.context.count(for: SharedFantasyMember.fetchRequest()) == 70)
    let records = FantasyRecords(SeasonLedger.all(try desk.context.fetch(SharedFantasySeason.fetchRequest())))
    let seasons = records.people.reduce(0) { $0 + $1.seasons }
    #expect(seasons == 70)
}
