import Core
import SwiftData
import SwiftUI

public extension GymTrackerModule {
    /// Gym on the home screen: the last workout and this week's days.
    ///
    /// - Parameter sessions: the finished ones, newest first.
    @MainActor
    static func homeTile(sessions: [WorkoutSession], asOf now: Date, calendar: Calendar = .current) -> HomeTile {
        guard let last = sessions.first else {
            return .prompt(.unused, name: "Gym", title: "No workouts yet", message: "Sets, weights and how they’re going", button: "Start a workout", shortButton: "Start", fact: "No workouts yet")
        }
        let week = WorkoutStats.weekTrained(sessions, asOf: now, calendar: calendar)
        let days = week.map { HomeTile.Day($0.day.formatted(Date.FormatStyle(locale: calendar.locale ?? .current, calendar: calendar, timeZone: calendar.timeZone).weekday(.narrow)), isDone: $0.trained) }
        let trained = week.count { $0.trained }
        let name = last.name.isEmpty ? "Workout" : last.name
        let day = TileDay.name(last.startedAt, asOf: now, calendar: calendar)
        let inSentence = TileDay.inSentence(last.startedAt, asOf: now, calendar: calendar)
        let fact = "\(name) \(inSentence)"
        guard trained > 0 else {
            let title = "No workouts yet this week"
            return HomeTile(
                .quiet,
                top: .init(eyebrow: "Gym", title: title, subtitle: "Last: \(fact)", detail: .week(days)),
                small: .init(eyebrow: "Gym", title: title, detail: .week(days)),
                wide: .init(title: "No workouts this week", subtitle: "Last: \(fact)", detail: .button("Start", .add())),
                fact: fact
            )
        }
        let sets = WorkoutStats.completedSetCount(for: last)
        return HomeTile(
            top: .init(
                title: name,
                subtitle: sets > 0 ? "\(day), \(counted(sets, "set"))" : day,
                figure: .init("\(trained)", trained == 1 ? "day this week" : "days this week"),
                detail: .week(days)
            ),
            small: .init(eyebrow: "Gym", title: name, subtitle: day, detail: .week(days)),
            wide: .init(title: name, subtitle: day, figure: .init("\(trained)", "this week"), detail: .week(days)),
            fact: fact
        )
    }

    /// A workout to fill in, started as it opens. Cancel takes it away again.
    @MainActor
    static func addView() -> some View {
        NewWorkoutView()
    }
}

private struct NewWorkoutView: View {
    @Environment(\.modelContext) private var modelContext
    @State private var session: WorkoutSession?

    var body: some View {
        Group {
            if let session { ActiveWorkoutView(session: session) } else { Color.clear }
        }
        .task {
            if session == nil { session = WorkoutSession.startEmpty(in: modelContext) }
        }
        // Swiped away, it would be left behind unfinished, in no list.
        .interactiveDismissDisabled()
    }
}
