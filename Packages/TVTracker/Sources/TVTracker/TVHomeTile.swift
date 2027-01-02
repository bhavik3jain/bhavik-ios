import Core
import SwiftData
import SwiftUI

public extension TVTrackerModule {
    /// TV on the home screen: the show with the newest episode to watch, and
    /// the next one to tick off.
    ///
    /// - Parameter unwatched: the library's unwatched episodes
    ///   (`Schedule.unwatched`).
    @MainActor
    static func homeTile(shows: [Show], unwatched: [Episode], asOf now: Date, calendar: Calendar = .current) -> HomeTile {
        guard !shows.isEmpty else {
            return .prompt(.unused, name: "TV", title: "No shows yet", message: "What you’re watching, and what’s next", button: "Add a show", shortButton: "Add", fact: "No shows yet")
        }
        guard let watching = nextUp(unwatched, asOf: now) else {
            let coming = Schedule.upcoming(episodes: unwatched, asOf: now).first
            let day = coming?.airDate.flatMap { calendar.date(from: EpisodeAlertPlanner.airDay(of: $0, calendar: calendar)) }
                .map { TileDay.name($0, asOf: now, calendar: calendar) }
            let text = coming.flatMap { coming in day.map { "\($0): \(coming.showName)" } } ?? ""
            let row = coming.flatMap { coming in day.map { HomeTile.Detail.rows([.init($0, coming.showName, emphasizesValue: true)]) } }
            let add = HomeTile.Detail.button("Add a show", .add())
            return HomeTile(
                .quiet,
                top: .init(eyebrow: "TV", title: "All caught up", detail: row ?? add),
                small: .init(eyebrow: "TV", title: "All caught up", detail: row ?? add),
                wide: .init(title: "All caught up", subtitle: text, detail: .button("Add show", .add())),
                fact: "All caught up"
            )
        }
        let (show, episodes) = watching
        let next = episodes[0]
        let season = "Season \(next.seasonNumber)"
        let isSpecial = next.seasonNumber == 0
        // Every copy two devices made of one episode is one episode.
        let ready = Set(episodes.map(tickID)).count
        let check = HomeTile.Check(id: tickID(next), "Episode \(next.episodeNumber)", note: next.name)
        let seen = seasonProgress(next, of: show, unwatched: unwatched)
        let all = Schedule.readyCount(episodes: unwatched, asOf: now)
        return HomeTile(
            top: .init(
                eyebrow: isSpecial ? "Specials" : season,
                title: show.name,
                figure: .init("\(ready)", "to watch"),
                detail: .checks([check])
            ),
            small: .init(eyebrow: "TV", title: show.name, subtitle: isSpecial ? "Specials" : season, figure: .init("\(ready)", "to watch")),
            wide: .init(
                title: show.name,
                subtitle: seen.map { "\(season), \($0.done) of \($0.total) watched" } ?? season,
                figure: .init("\(ready)", "to watch"),
                detail: seen.map { .progress($0) } ?? .none
            ),
            fact: "\(counted(all, "episode")) to watch"
        )
    }

    /// Ticks off the episode a tile's check is for, every copy of it.
    @MainActor
    static func tick(_ id: String, in unwatched: [Episode], context: ModelContext) {
        guard let episode = unwatched.first(where: { tickID($0) == id }) else { return }
        episode.toggleWatched()
        try? context.save()
    }

    /// Add a Show on its own, over whatever's on screen.
    @MainActor
    static func addView() -> some View {
        AddShowView().tint(Look.blue)
    }

    private static func tickID(_ episode: Episode) -> String {
        "\(episode.show?.tmdbID ?? 0)|\(episode.show?.name ?? "")|\(episode.seasonNumber)|\(episode.episodeNumber)"
    }

    /// The watched show whose latest episode to watch is the newest, and its
    /// aired episodes in running order. Not the one that has waited longest:
    /// that's the show somebody gave up on.
    static func nextUp(_ unwatched: [Episode], asOf now: Date) -> (Show, [Episode])? {
        var ready: [PersistentIdentifier: (show: Show, newest: Date, episodes: [Episode])] = [:]
        for episode in unwatched {
            guard let aired = episode.airDate, aired <= now, let show = episode.show, show.status == .watching else { continue }
            var entry = ready[show.persistentModelID] ?? (show, aired, [])
            entry.newest = max(entry.newest, aired)
            entry.episodes.append(episode)
            ready[show.persistentModelID] = entry
        }
        return ready.values.max { ($0.newest, $1.show.name) < ($1.newest, $0.show.name) }.map { entry in
            (entry.show, entry.episodes.sorted { ($0.seasonNumber, $0.episodeNumber) < ($1.seasonNumber, $1.episodeNumber) })
        }
    }

    /// How much of the season has been watched. Counted in the store: walking
    /// `show.episodes` fetches each one on its own (see `Schedule`).
    private static func seasonProgress(_ episode: Episode, of show: Show, unwatched: [Episode]) -> LookProgress? {
        let (season, name, tmdbID) = (episode.seasonNumber, show.name, show.tmdbID)
        let descriptor = FetchDescriptor<Episode>(predicate: #Predicate {
            $0.seasonNumber == season && $0.show?.name == name && $0.show?.tmdbID == tmdbID
        })
        guard season > 0, let total = try? show.modelContext?.fetchCount(descriptor), total > 0 else { return nil }
        let left = unwatched.count { $0.seasonNumber == season && $0.show?.persistentModelID == show.persistentModelID }
        return LookProgress(done: total - left, total: total)
    }
}
