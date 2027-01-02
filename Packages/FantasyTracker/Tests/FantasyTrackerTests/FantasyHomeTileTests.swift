import Core
import Foundation
import Testing
@testable import FantasyTracker

@Test func theTileRanksWhoHasWonTheMostWeeks() {
    let tile = FantasyTile.make([season(wins: [
        win(.week(1), "Ana", paid: true), win(.week(2), "Ana"), win(.week(3), "Ben", paid: true), win(.week(4), "Cleo", paid: true),
    ])], asOf: now)
    guard case .leaders(let leaders, let footer) = tile.small.detail else { Issue.record("No leaders"); return }
    #expect(leaders.map(\.name) == ["Ana", "Ben", "Cleo"])
    #expect(leaders.map(\.fraction) == [1, 0.5, 0.5])
    #expect(leaders[0].value == "2 wins")
    #expect(footer == "\(FantasyMoney.text(900)) to pay out")
    #expect(tile.fact == "Ana leads")
    #expect(tile.state == .active)
}

@Test func levelAtTheTopNobodyLeadsAlone() {
    let two = FantasyTile.make([season(wins: [win(.week(1), "Ana"), win(.week(2), "Ben")])], asOf: now)
    #expect(two.fact == "Ana and Ben lead")
    let three = FantasyTile.make([season(wins: [win(.week(1), "Ana"), win(.week(2), "Ben"), win(.week(3), "Cleo")])], asOf: now)
    #expect(three.fact == "Ana and others lead")
}

@Test func aSeasonWithNoWinsAndNoSeasonAtAll() {
    #expect(FantasyTile.make([season()], asOf: now).state == .quiet)
    #expect(FantasyTile.make([season()], asOf: now).small.detail == .button("Open the season", .open))
    #expect(FantasyTile.make([], asOf: now).state == .unused)
}
