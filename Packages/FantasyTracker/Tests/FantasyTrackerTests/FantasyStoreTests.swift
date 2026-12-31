import Core
import CoreData
import Foundation
import Testing
@testable import FantasyTracker

/// A fresh, uniquely-named in-memory container per test: Swift Testing runs
/// tests in parallel, and two containers under one name share a store URL.
@MainActor
func makeDesk() -> FantasyDesk {
    let container = CloudSharedStore.makeContainer(
        name: "FantasyTests-\(UUID().uuidString)",
        model: FantasyModel.make(),
        containerID: "iCloud.com.bhavikjain.trackers.tests",
        inMemory: true
    )
    return FantasyDesk(context: container.viewContext, container: container)
}

/// Counts saves, so "changes nothing" can be told from "changes it back".
@MainActor
private final class Saves {
    private(set) var count = 0
    private var token: (any NSObjectProtocol)?

    init(_ desk: FantasyDesk) {
        token = NotificationCenter.default.addObserver(forName: .NSManagedObjectContextDidSave, object: desk.context, queue: nil) { _ in
            MainActor.assumeIsolated { self.count += 1 }
        }
    }

    func stop() { token.map(NotificationCenter.default.removeObserver) }
}

@MainActor
private func addSeason(_ desk: FantasyDesk, _ year: Int = 2024, _ people: [String] = ["Ana", "Ben", "Cleo"]) throws -> SharedFantasySeason {
    var draft = SeasonDraft(year: year, buyIn: "30", weeklyPrize: "9", weekCount: 4, draftDate: now)
    let known = try desk.context.fetch(SharedFantasyManager.fetchRequest()).map { (id: $0.uri, name: $0.name) }
    for name in people { draft.add(name, among: known) }
    return desk.addSeason(draft, asOf: now, locale: us)
}

@MainActor
private func person(_ desk: FantasyDesk, _ name: String) throws -> SharedFantasyManager {
    try #require(try desk.context.fetch(SharedFantasyManager.fetchRequest(predicate: NSPredicate(format: "name == %@", name))).first)
}

// MARK: - Seasons

@MainActor
@Test func aSeasonGoesInAndComesBackOut() throws {
    let desk = makeDesk()
    let season = try addSeason(desk)
    let ledger = SeasonLedger(season)
    #expect(ledger.members.map(\.name) == ["Ana", "Ben", "Cleo"])
    #expect(ledger.championShare == 9000 - 3600)
    #expect(ledger.runnerUpPrize == nil)
    #expect(ledger.unpaid.count == 3)
    #expect(!desk.context.hasChanges)
    #expect(!season.objectID.isTemporaryID)

    try addSeason(desk, 2025, ["Ana", "Dev"]).league.map { #expect($0 == season.league) }
    #expect(try desk.context.count(for: SharedFantasyManager.fetchRequest()) == 4, "Ana is the same person")
    #expect(try desk.context.count(for: SharedFantasyLeague.fetchRequest()) == 1)
}

@MainActor
@Test func editingWritesOnlyWhatChanged() throws {
    let desk = makeDesk()
    let season = try addSeason(desk)
    let original = SeasonDraft.editing(SeasonLedger(season), asOf: now, locale: us)
    let saves = Saves(desk)
    defer { saves.stop() }
    desk.apply(original, over: original, to: season, locale: us)
    #expect(saves.count == 0)

    // Somebody else changes the notes while it's open.
    season.notes = "Theirs"
    var draft = original
    draft.buyIn = ""
    draft.link = " example.com "
    draft.remove(try person(desk, "Ben").uri)
    draft.add("Dev", among: [])
    draft.setPosition(1, for: draft.members[0].id)
    desk.apply(draft, over: original, to: season, locale: us)

    let ledger = SeasonLedger(season)
    #expect(ledger.notes == "Theirs")
    #expect(ledger.buyIn == nil, "Blank is not known, not $0")
    #expect(ledger.leagueLink == "example.com")
    #expect(ledger.members.map(\.name) == ["Ana", "Cleo", "Dev"])
    #expect(ledger.draftOrder.map(\.name) == ["Ana"])
}

@MainActor
@Test func aWinnerStaysInTheSeason() throws {
    let desk = makeDesk()
    let season = try addSeason(desk)
    let ana = try person(desk, "Ana").uri
    desk.setWinners([ana], of: .week(1), in: season)
    let original = SeasonDraft.editing(SeasonLedger(season), asOf: now, locale: us)
    var draft = original
    draft.remove(ana)
    desk.apply(draft, over: original, to: season, locale: us)
    #expect(SeasonLedger(season).members.count == 3)
}

@MainActor
@Test func deletingASeasonLeavesThePeople() throws {
    let desk = makeDesk()
    let season = try addSeason(desk)
    desk.setWinners([try person(desk, "Ana").uri], of: .champion, in: season)
    desk.delete(season)
    #expect(try desk.context.count(for: SharedFantasyMember.fetchRequest()) == 0)
    #expect(try desk.context.count(for: SharedFantasyResult.fetchRequest()) == 0)
    #expect(try desk.context.count(for: SharedFantasyManager.fetchRequest()) == 3)
    #expect(SeasonLedger.all([season]).isEmpty, "A deleted one still held is skipped")
}

// MARK: - Winners and payments

@MainActor
@Test func aTieKeepsWhoeverWasAlreadyPaid() throws {
    let desk = makeDesk()
    let season = try addSeason(desk)
    let (ana, ben) = (try person(desk, "Ana").uri, try person(desk, "Ben").uri)
    desk.setWinners([ana], of: .week(1), in: season, asOf: now)
    desk.togglePaidOut(SeasonLedger(season).awards[0], in: season, asOf: now)
    desk.setWinners([ana, ben], of: .week(1), in: season, asOf: now.addingTimeInterval(5))

    var awards = SeasonLedger(season).awards
    #expect(awards.map(\.name) == ["Ana", "Ben"])
    #expect(awards.map(\.amount) == [450, 450])
    #expect(awards.map(\.isPaid) == [true, false])

    desk.setWinners([ben], of: .week(1), in: season)
    awards = SeasonLedger(season).awards
    #expect(awards.map(\.name) == ["Ben"])
    #expect(awards.map(\.amount) == [900])

    let saves = Saves(desk)
    defer { saves.stop() }
    desk.setWinners([ben], of: .week(1), in: season)
    #expect(saves.count == 0)
}

@MainActor
@Test func markAllPaidIsOneSaveForOnePerson() throws {
    let desk = makeDesk()
    let season = try addSeason(desk)
    let (ana, ben) = (try person(desk, "Ana").uri, try person(desk, "Ben").uri)
    desk.setWinners([ana], of: .week(1), in: season)
    desk.setWinners([ana], of: .week(2), in: season)
    desk.setWinners([ben], of: .week(3), in: season)
    let owed = try #require(SeasonLedger(season).owed.first)
    #expect(owed.total == 1800)

    let saves = Saves(desk)
    defer { saves.stop() }
    desk.markAllPaid(owed, in: season)
    #expect(saves.count == 1)
    #expect(SeasonLedger(season).owed.map(\.name) == ["Ben"])
}

@MainActor
@Test func copiesFromTwoDevicesChangeTogetherAndAreNeverDeleted() throws {
    let desk = makeDesk()
    let season = try addSeason(desk)
    let ana = try person(desk, "Ana")
    _ = SharedFantasyResult(.week(1), manager: ana, season: season, asOf: now)
    _ = SharedFantasyResult(.week(1), manager: ana, season: season, asOf: now.addingTimeInterval(9))
    _ = SharedFantasyMember(manager: ana, season: season)
    try desk.context.save()

    #expect(SeasonLedger(season).awards.count == 1)
    desk.togglePaidOut(SeasonLedger(season).awards[0], in: season)
    #expect(SeasonLedger(season).awards[0].isPaid)
    desk.togglePaidOut(SeasonLedger(season).awards[0], in: season)
    #expect(!SeasonLedger(season).awards[0].isPaid, "Not still paid by the other copy")

    desk.toggleBuyIn(of: ana.uri, in: season)
    #expect(SeasonLedger(season).paidCount == 1)
    desk.toggleBuyIn(of: ana.uri, in: season)
    #expect(SeasonLedger(season).paidCount == 0)
    #expect(season.livingResults.count == 2)
    #expect(season.livingMembers.count == 4)
}

@MainActor
@Test func anAmountCanBeChangedAndPutBack() throws {
    let desk = makeDesk()
    let season = try addSeason(desk)
    desk.setWinners([try person(desk, "Ana").uri], of: .week(1), in: season)
    desk.setAmount(1234, for: SeasonLedger(season).awards[0], in: season)
    #expect(SeasonLedger(season).awards[0].amount == 1234)
    desk.setAmount(nil, for: SeasonLedger(season).awards[0], in: season)
    #expect(SeasonLedger(season).awards[0].amount == 900)
}

@MainActor
@Test func aWinWhosePersonHasNotSyncedIsStillShown() throws {
    let desk = makeDesk()
    let season = try addSeason(desk)
    let result = SharedFantasyResult(.week(1), manager: try person(desk, "Ana"), season: season, asOf: now)
    result.manager = nil
    #expect(SeasonLedger(season).awards.map(\.name) == ["Someone"])
}

// MARK: - People

@MainActor
@Test func mergingMovesEverythingOver() throws {
    let desk = makeDesk()
    let first = try addSeason(desk, 2023, ["Ana", "Theo"])
    let second = try addSeason(desk, 2024, ["Ana", "Teddy"])
    let (theo, teddy, ana) = (try person(desk, "Theo"), try person(desk, "Teddy"), try person(desk, "Ana"))
    desk.setWinners([theo.uri], of: .champion, in: first)
    desk.setWinners([teddy.uri], of: .champion, in: second)
    #expect(desk.sharedYears(theo, teddy).isEmpty)
    #expect(desk.sharedYears(theo, ana) == [2023])

    #expect(!desk.merge(theo, into: theo))
    #expect(desk.merge(teddy, into: theo))
    #expect(theo.aliases == ["Teddy"])
    #expect(try desk.context.count(for: SharedFantasyManager.fetchRequest()) == 2)
    let records = FantasyRecords(SeasonLedger.all([first, second]))
    #expect(records.person(theo.uri)?.titles == 2)
    #expect(records.person(theo.uri)?.seasons == 2)
}

@MainActor
@Test func mergingTwoFromOneSeasonLeavesOneOfThem() throws {
    let desk = makeDesk()
    let season = try addSeason(desk, 2024, ["Ana", "Theo", "Teddy"])
    let (theo, teddy) = (try person(desk, "Theo"), try person(desk, "Teddy"))
    desk.setWinners([theo.uri, teddy.uri], of: .week(1), in: season)
    desk.merge(teddy, into: theo)
    #expect(SeasonLedger(season).members.count == 2)
    #expect(SeasonLedger(season).awards.map(\.amount) == [900])
}

@MainActor
@Test func onlySomebodyWhoNeverPlayedCanBeDeleted() throws {
    let desk = makeDesk()
    let season = try addSeason(desk)
    let ana = try person(desk, "Ana")
    #expect(!desk.delete(ana))
    let spare = desk.addManager("Zoe", to: try #require(season.league), asOf: now)
    #expect(desk.delete(spare))
    #expect(try desk.context.count(for: SharedFantasyManager.fetchRequest()) == 3)
}

@MainActor
@Test func aNewNameRemembersTheOldOne() throws {
    let desk = makeDesk()
    _ = try addSeason(desk)
    let ana = try person(desk, "Ana")
    desk.rename(ana, to: "  Ana   Lopez ")
    #expect(ana.name == "Ana Lopez")
    #expect(ana.aliases == ["Ana"])
    desk.rename(ana, to: "")
    #expect(ana.name == "Ana Lopez")
    ana.aliasesEncoded = "{not json"
    #expect(ana.aliases.isEmpty)
}

// MARK: - Sharing

@MainActor
@Test func aNewSeasonGoesIntoTheLeagueSharedWithThisDevice() throws {
    let desk = makeDesk()
    let container = try #require(desk.container)
    let mine = try #require(try addSeason(desk).league)
    let sharedStore = try #require(container.persistentStoreCoordinator.persistentStores.first { $0 != container.privatePersistentStore })
    let theirs = SharedFantasyLeague(context: desk.context, name: "Theirs")
    desk.context.assign(theirs, to: sharedStore)
    try desk.context.save()

    // Copied from mine, whose people can't be used in another store.
    let draft = SeasonDraft.new(after: SeasonLedger(try #require(mine.seasons?.first)), asOf: now, locale: us)
    let season = desk.addSeason(draft, asOf: now, locale: us)
    #expect(season.league == theirs)
    let everything: [NSManagedObject] = [season] + season.livingMembers + season.livingMembers.compactMap(\.manager)
    #expect(everything.count == 7)
    #expect(everything.allSatisfy { $0.objectID.persistentStore == sharedStore })
    #expect(!desk.context.hasChanges)
    #expect(FantasyLeagueResolver.own(in: desk.context, container: container) == mine)
}

// MARK: - Importing

@MainActor
@Test func importingTwiceAddsNothing() throws {
    let desk = makeDesk()
    let notes = FantasyNote.parse(NoteSamples.league, calendar: utc)
    let plan = desk.plan(for: notes)
    #expect(try desk.context.count(for: SharedFantasyLeague.fetchRequest()) == 0, "Looking makes nothing")
    #expect(desk.importSeasons(plan, selected: plan.defaultSelection, asOf: now, calendar: utc) == 3)

    let ledgers = SeasonLedger.all(try desk.context.fetch(SharedFantasySeason.fetchRequest()))
    #expect(ledgers.map(\.year) == [2021, 2020, 2019])
    // Saved, it's exactly what the preview showed.
    for (saved, previewed) in zip(ledgers, plan.seasons.map(\.ledger)) {
        #expect(saved.members.map(\.name) == previewed.members.map(\.name))
        #expect(saved.members.map(\.isPaid) == previewed.members.map(\.isPaid))
        #expect(saved.awards.map(\.name) == previewed.awards.map(\.name))
        #expect(saved.awards.map(\.amount) == previewed.awards.map(\.amount))
        #expect(saved.awards.map(\.isPaid) == previewed.awards.map(\.isPaid))
    }
    #expect(try person(desk, "Theo Marsh").aliases == ["Theo"])
    #expect(try person(desk, "Lucia").aliases == ["Lu"])

    let saves = Saves(desk)
    defer { saves.stop() }
    let again = desk.plan(for: notes)
    #expect(again.defaultSelection.isEmpty)
    #expect(again.people.allSatisfy { !$0.isNew })
    #expect(desk.importSeasons(again, selected: again.defaultSelection, asOf: now, calendar: utc) == 0)
    // Even when somebody picks them all anyway.
    #expect(desk.importSeasons(again, selected: Set(again.seasons.map(\.id)), asOf: now, calendar: utc) == 0)
    #expect(saves.count == 0)
}

@MainActor
@Test func importingOverASeasonOnlyFillsItIn() throws {
    let desk = makeDesk()
    let season = try addSeason(desk, 2024, ["Ana", "Ben"])
    let (ana, ben) = (try person(desk, "Ana").uri, try person(desk, "Ben").uri)
    desk.setWinners([ben], of: .week(1), in: season)
    let plan = desk.plan(for: FantasyNote.parse("""
    Fantasy Football 2024
    - [ ] Buy in is 99 dollars
    - [x] Ana
    - [x] Dev
    1\tAna\tYes
    2\tAna\tYes
    """, calendar: utc))
    #expect(desk.importSeasons(plan, selected: [0], asOf: now, calendar: utc) == 0)
    let ledger = SeasonLedger(season)
    #expect(ledger.buyIn == 3000)
    #expect(ledger.members.map(\.name) == ["Ana", "Ben", "Dev"])
    #expect(ledger.members.first?.isPaid == false, "What's here isn't ticked by the note")
    #expect(ledger.awards(for: .week(1)).map(\.personID) == [ben])
    #expect(ledger.awards(for: .week(2)).map(\.personID) == [ana])
}

#if DEBUG
@MainActor
@Test func theSeedMakesFourSeasonsOnce() throws {
    let desk = makeDesk()
    FantasyDebugSeed.run(context: desk.context, container: desk.container, asOf: now, calendar: utc)
    FantasyDebugSeed.run(context: desk.context, container: desk.container, asOf: now, calendar: utc)
    let seasons = try desk.context.fetch(SharedFantasySeason.fetchRequest())
    let ledgers = SeasonLedger.all(seasons)
    #expect(ledgers.map(\.year) == [2026, 2025, 2024, 2023])
    #expect(ledgers.allSatisfy { $0.members.count == 10 && ($0.championShare ?? 1) > 0 })
    #expect(ledgers.dropFirst().allSatisfy { !$0.champions.isEmpty && $0.firstUndecidedWeek == nil })
    #expect(ledgers[0].draftOrder.map(\.draftPosition) == Array(1...10))
    #expect(FantasyTrackerModule.homeDetail(seasons: seasons, asOf: now) == "2026 · Week 9 winner needed")
}
#endif

// MARK: - What a partner is told

@MainActor
private func described(_ object: NSManagedObject, _ kind: SharedChangeKind, _ properties: Set<String> = []) -> String? {
    FantasyTrackerModule.describeSharedChange(object, SharedObjectChange(kind: kind, updatedProperties: properties))?.action
}

@MainActor
@Test func sharedChangesSayWhatHappened() throws {
    let desk = makeDesk()
    let season = try addSeason(desk)
    let ana = try person(desk, "Ana")
    desk.setWinners([ana.uri], of: .week(9), in: season)
    desk.setWinners([ana.uri], of: .champion, in: season)
    let week = try #require(season.livingResults.first { $0.slot == .week(9) })
    let champion = try #require(season.livingResults.first { $0.slot == .champion })
    let member = try #require(season.livingMembers.first { $0.manager == ana })

    #expect(described(season, .inserted) == "added the 2024 season")
    #expect(described(season, .updated, ["buyInCents"]) == "edited the 2024 season")
    #expect(described(member, .inserted) == "added Ana to 2024")
    #expect(described(member, .updated, ["buyInPaidAt"]) == "marked Ana's 2024 buy-in as unpaid")
    #expect(described(member, .updated, ["draftPosition"]) == "changed the 2024 draft order")
    #expect(described(week, .inserted) == "made Ana the week 9 winner")
    #expect(described(champion, .inserted) == "made Ana the 2024 champion")
    week.paidOutAt = now
    #expect(described(week, .updated, ["paidOutAt"]) == "marked Ana's week 9 prize as paid")
    #expect(described(week, .updated, ["amountCents"]) == "changed Ana's week 9 prize")
    #expect(described(ana, .inserted) == "added Ana to the league")
    #expect(described(ana, .updated, ["name", "aliasesEncoded"]) == "changed a name to Ana")

    let league = try #require(season.league)
    let description = FantasyTrackerModule.describeSharedChange(week, SharedObjectChange(kind: .inserted))
    #expect(description?.rootID == league.objectID)
    #expect(description?.rootTitle == "Fantasy Football")
}

@MainActor
@Test func bookkeepingSaysNothing() throws {
    let desk = makeDesk()
    let season = try addSeason(desk)
    let ana = try person(desk, "Ana")
    let league = try #require(season.league)
    // Core Data marks both ends changed for everything added to them.
    #expect(described(league, .updated, ["seasons", "managers"]) == nil)
    #expect(described(season, .updated, ["results", "members"]) == nil)
    #expect(described(ana, .updated, ["memberships", "results"]) == nil)
    #expect(described(ana, .updated, ["aliasesEncoded"]) == nil)
    #expect(described(league, .updated, ["name"]) == "updated Fantasy Football")
    let member = try #require(season.livingMembers.first)
    member.season = nil
    #expect(described(member, .inserted) == nil)
}

// MARK: - The model

@MainActor
@Test func theModelIsOneCloudKitAccepts() {
    let model = FantasyModel.make()
    #expect(model.entities.count == 5)
    for entity in model.entities {
        #expect(entity.managedObjectClassName.hasSuffix(entity.name ?? "?"))
        for attribute in entity.attributesByName.values {
            #expect(attribute.isOptional || attribute.defaultValue != nil, "\(attribute.name)")
        }
        for relationship in entity.relationshipsByName.values {
            #expect(relationship.isOptional)
            #expect(relationship.inverseRelationship?.inverseRelationship == relationship, "\(relationship.name)")
        }
    }
}
