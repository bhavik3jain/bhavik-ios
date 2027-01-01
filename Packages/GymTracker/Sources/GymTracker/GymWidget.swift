import Core
import Foundation

public extension GymTrackerModule {
    /// The Home Screen widget's headline. Not the hub row's "Last workout 2
    /// days ago", which is always as of this moment and would be wrong on the
    /// days written ahead.
    @MainActor
    static func widgetHeadline(sessions: [WorkoutSession], asOf now: Date) -> String {
        guard let last = sessions.first else { return "No workouts yet" }
        let trained = WorkoutStats.weekTrained(sessions, asOf: now).count { $0.trained }
        return trained > 0
            ? "\(counted(trained, "day")) this week"
            : "Last workout \(last.startedAt.formatted(.dateTime.month(.abbreviated).day()))"
    }

    /// Its lines: the latest workouts and their dates.
    @MainActor
    static func widgetLines(sessions: [WorkoutSession]) -> [WidgetLine] {
        sessions.prefix(3).map {
            WidgetLine($0.name.isEmpty ? "Workout" : $0.name, value: $0.startedAt.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
        }
    }
}
