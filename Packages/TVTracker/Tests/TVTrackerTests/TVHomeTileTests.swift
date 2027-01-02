import Core
import Foundation
import SwiftData
import Testing
@testable import TVTracker

@MainActor
private func makeContext() throws -> ModelContext {
    let schema = Schema(TVTrackerModule.models)
    return ModelContext(try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)]))
}

private let now = Date(timeIntervalSince1970: 1_790_000_000)

/// A watched first episode, then one for each of `days` from now.
@MainActor
private func show(_ name: String, airing days: [Int], in context: ModelContext) -> Show {
    let show = Show(name: name)
    show.status = .watching
    context.insert(show)
    for (index, day) in ([-400] + days).enumerated() {
        let episode = Episode(name: "", seasonNumber: 1, episodeNumber: index + 1, airDate: now.addingTimeInterval(Double(day) * 86_400))
        episode.show = show
        if index == 0 { episode.setWatched(true, at: now) }
        context.insert(episode)
    }
    return show
}

@MainActor
private func unwatched(_ context: ModelContext) throws -> [Episode] {
    try context.fetch(FetchDescriptor<Episode>()).filter { !$0.isWatched }
}

@MainActor
@Test func theTileIsTheShowWithTheNewestEpisodeToWatch() throws {
    let context = try makeContext()
    let shows = [show("Harbour Lights", airing: [-10, -3, 4], in: context), show("Given Up On", airing: [-300], in: context)]
    try context.save()
    let tile = TVTrackerModule.homeTile(shows: shows, unwatched: try unwatched(context), asOf: now)
    #expect(tile.top.title == "Harbour Lights")
    #expect(tile.top.figure == .init("2", "to watch"))
    #expect(tile.fact == "3 episodes to watch")
    guard case .checks(let checks, _) = tile.top.detail, let check = checks.first else { Issue.record("Nothing to tick"); return }
    #expect(check.title == "Episode 2")

    TVTrackerModule.tick(check.id, in: try unwatched(context), context: context)
    #expect(try unwatched(context).filter { $0.show?.name == "Harbour Lights" }.map(\.episodeNumber).sorted() == [3, 4])
}

@MainActor
@Test func caughtUpSaysWhatComesNextAndNoShowsAsksForOne() throws {
    let context = try makeContext()
    let shows = [show("Harbour Lights", airing: [3], in: context)]
    try context.save()
    let tile = TVTrackerModule.homeTile(shows: shows, unwatched: try unwatched(context), asOf: now)
    #expect(tile.state == .quiet)
    #expect(tile.top.title == "All caught up")
    #expect(tile.wide.subtitle.hasSuffix(": Harbour Lights"))
    #expect(TVTrackerModule.homeTile(shows: [], unwatched: [], asOf: now).state == .unused)
}

@MainActor
@Test func watchingLeadsWithTheSameShowAsTheTile() throws {
    let context = try makeContext()
    let (old, new) = (show("Old Show", airing: [-90, -80], in: context), show("New Show", airing: [-3, 4], in: context))
    let unwatched = (old.episodes ?? []).filter { !$0.isWatched } + (new.episodes ?? []).filter { !$0.isWatched }
    let lead = try #require(TVTrackerModule.nextUp(unwatched, asOf: now))
    #expect(lead.0 === new)
    #expect(lead.1.map(\.episodeNumber) == [2], "Not the one still to air")
    #expect(TVTrackerModule.nextUp([], asOf: now) == nil)
}
