import SwiftData
import Core
import SwiftUI

struct WorkoutsListView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Routine.createdAt) private var routines: [Routine]
    @Query(filter: #Predicate<WorkoutSession> { $0.finishedAt != nil }, sort: \WorkoutSession.startedAt, order: .reverse)
    private var pastSessions: [WorkoutSession]

    @State private var activeSession: WorkoutSession?
    @State private var showingNewRoutine = false
    @State private var openedSession: WorkoutSession?
    @Environment(\.moduleLayout) private var layout

    var body: some View {
        NavigationStack {
            Group {
                if layout == .sidebar {
                    MacWorkoutsView(
                        routines: routines,
                        sessions: pastSessions,
                        start: startSession(from:),
                        open: { openedSession = $0 },
                        deleteRoutine: { modelContext.delete($0) },
                        deleteSession: { modelContext.delete($0) }
                    )
                } else {
                    phone
                }
            }
            .navigationTitle("Workouts")
            .moduleScreen()
            .navigationDestination(item: $openedSession) { SessionSummaryView(session: $0) }
            .toolbar {
                if layout == .sidebar {
                    BarItem {
                        Button("New Routine", systemImage: "list.bullet.rectangle") { showingNewRoutine = true }
                    }
                    BarItem {
                        Button {
                            startEmptyWorkout()
                        } label: {
                            Label("Start Workout", systemImage: "play.fill")
                                .labelStyle(.titleAndIcon)
                        }
                        .moduleProminentAction()
                        .tint(GymTrackerModule.accent.color)
                    }
                } else {
                    BarItem {
                        Menu("Add", systemImage: "plus") {
                            Button("Start Empty Workout", systemImage: "play", action: startEmptyWorkout)
                            Button("New Routine", systemImage: "list.bullet.rectangle") { showingNewRoutine = true }
                        }
                    }
                }
            }
            .sheet(isPresented: $showingNewRoutine) {
                RoutineEditorView()
            }
            .fullScreenCover(item: $activeSession) { session in
                ActiveWorkoutView(session: session)
            }
        }
    }

    private var phone: some View {
        CardPage {
            if let last = pastSessions.first {
                HomeTileView(GymTrackerModule.homeTile(sessions: pastSessions, asOf: .now), size: .top, name: last.name) { _ in openedSession = last }
            }

            // Starting one is the reason for the screen, so it comes before
            // what's been done.
            CardGroup("Start a workout") {
                ForEach(routines) { routine in
                    Button { startSession(from: routine) } label: {
                        LookRow(routine.name, systemImage: "play", value: counted(routine.orderedExercises.count, "exercise"), showsChevron: false)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("Start", systemImage: "play") { startSession(from: routine) }
                        Button("Delete Routine", systemImage: "trash", role: .destructive) { modelContext.delete(routine) }
                    }
                    .swipeActions {
                        Button("Delete", systemImage: "trash", role: .destructive) { modelContext.delete(routine) }
                    }
                }
                Button(action: startEmptyWorkout) {
                    LookRow("Empty workout", systemImage: "play", showsChevron: false)
                }
                .buttonStyle(.plain)
                Button { showingNewRoutine = true } label: {
                    LookRow("New routine", systemImage: "plus", showsChevron: false)
                }
                .buttonStyle(.plain)
            }

            if !pastSessions.isEmpty {
                CardGroup("History") {
                    ForEach(pastSessions.prefix(20)) { session in
                        Button { openedSession = session } label: {
                            LookRow(session.name.isEmpty ? "Workout" : session.name, value: session.startedAt.formatted(.dateTime.month(.abbreviated).day()))
                        }
                        .buttonStyle(.plain)
                        // The cascade takes the workout's sets with it, so
                        // Progress and an exercise's best set stop counting
                        // them; its routine stays.
                        .contextMenu {
                            Button("Open", systemImage: "arrow.up.forward.app") { openedSession = session }
                            Button("Delete Workout", systemImage: "trash", role: .destructive) { modelContext.delete(session) }
                        }
                        .swipeActions {
                            Button("Delete", systemImage: "trash", role: .destructive) { modelContext.delete(session) }
                        }
                    }
                }
            }
        }
    }

    private func startEmptyWorkout() {
        activeSession = WorkoutSession.startEmpty(in: modelContext)
    }

    private func startSession(from routine: Routine) {
        activeSession = WorkoutSession.start(from: routine, in: modelContext)
    }
}
