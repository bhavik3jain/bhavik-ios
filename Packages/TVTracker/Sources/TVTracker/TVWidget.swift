import Core
import Foundation

public extension TVTrackerModule {
    /// The hub row's line, as of `now`.
    @MainActor
    static func homeDetail(shows: [Show], episodes: [Episode], asOf now: Date = .now) -> String {
        let ready = Schedule.readyCount(episodes: episodes, asOf: now)
        if ready > 0 { return "\(counted(ready, "episode")) ready" }
        if shows.isEmpty { return "No shows yet" }
        let upcoming = Schedule.upcoming(episodes: episodes, asOf: now).count
        return upcoming > 0 ? "Nothing to watch, \(upcoming) coming up" : "All caught up"
    }

    /// The Home Screen widget's lines: shows with something to watch, then
    /// what airs next.
    @MainActor
    static func widgetLines(episodes: [Episode], asOf now: Date) -> [WidgetLine] {
        let glance = Schedule.glance(episodes: episodes, asOf: now)
        let ready = glance.backlog.shows.map { WidgetLine($0.showName, value: "\($0.episodeCount) ready") }
        let calendar = Calendar.current
        // The day it airs, not the moment stored: that's midnight UTC, still
        // the evening before in America.
        let next = glance.upcoming.map { episode in
            let day = episode.airDate.flatMap { calendar.date(from: EpisodeAlertPlanner.airDay(of: $0, calendar: calendar)) }
            return WidgetLine(episode.showName, value: day?.formatted(.dateTime.month(.abbreviated).day()) ?? "")
        }
        return Array((ready + next).prefix(3))
    }
}
