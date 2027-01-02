import Foundation
import Testing
@testable import FantasyTracker

@Test func aSeasonUnderWayLeadsWithWhatHappensNext() {
    let ledger = season(wins: [win(.week(1), "Ana", paid: true), win(.week(2), "Ana"), win(.week(3), "Ben", paid: true)])
    let lead = SeasonLead(ledger, asOf: now)
    #expect(lead.eyebrow == "Next")
    #expect(lead.title.lowercased() == ledger.statusText(asOf: now).lowercased())
    #expect(lead.title.first?.isUppercase == true)
    #expect(lead.aside.hasSuffix("to pay out"))
    #expect(lead.leaders.map(\.name) == ["Ana", "Ben"])
    #expect(lead.figure.isEmpty)
}

@Test func aFinishedSeasonLeadsWithItsChampion() {
    let lead = SeasonLead(season(wins: [win(.champion, "Cleo", paid: true, amount: 5000)]), asOf: now)
    #expect(lead.eyebrow == "Champion")
    #expect(lead.title == "Cleo")
    #expect(lead.leaders.isEmpty)
    #expect(lead.aside.isEmpty)
}
