import Core
import CoreData
import SwiftUI

/// The top of the Mac's Plan: what's still to arrange, a tap from the whole
/// list. The phone's is `PhoneTripTasksCard`.
struct TripTasksCard: View {
    let trip: SharedTrip
    let canEdit: Bool
    let now: Date
    let open: () -> Void

    @FetchRequest private var tasks: FetchedResults<SharedTripTask>

    init(trip: SharedTrip, canEdit: Bool, now: Date, open: @escaping () -> Void) {
        self.trip = trip
        self.canEdit = canEdit
        self.now = now
        self.open = open
        _tasks = FetchRequest(fetchRequest: SharedTripTask.fetch(of: trip))
    }

    var body: some View {
        let board = TripTaskBoard(tasks)
        switch TripTaskCardState.of(isEmpty: board.isEmpty, phase: trip.dates.phase(asOf: now), canEdit: canEdit) {
        case .hidden:
            EmptyView()
        case .add:
            Section {
                Button(action: open) {
                    Label("Add something to arrange", systemImage: "checklist")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        case .list:
            Section {
                Button(action: open) {
                    summary(board, today: TripDay(now))
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Opens the list")
            }
        }
    }

    private func summary(_ board: TripTaskBoard, today: TripDay) -> some View {
        let accent = TripTrackerModule.accent.color
        let overdue = board.overdueCount(on: today)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: board.open.isEmpty ? "checkmark.circle.fill" : "checklist")
                    .foregroundStyle(accent)
                    .accessibilityHidden(true)
                Text(board.headline)
                    .fontWeight(.semibold)
                    .monospacedDigit()
                if overdue > 0 {
                    Text("\(overdue) overdue")
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(.orange)
                }
                Spacer(minLength: 6)
                Image(systemName: "chevron.forward")
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .font(.subheadline)

            ForEach(board.next(3)) { entry in
                HStack(spacing: 8) {
                    Image(systemName: entry.kind.symbolName)
                        .foregroundStyle(.secondary)
                        .frame(width: 20)
                        .accessibilityHidden(true)
                    Text(entry.title)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    if let due = entry.dueText(on: today) {
                        Text(due)
                            .font(.caption)
                            .foregroundStyle(entry.isOverdue(on: today) ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                            .layoutPriority(1)
                    }
                }
                .font(.subheadline)
            }
        }
        .padding(.vertical, 2)
    }
}

/// The phone's Plan: how much is arranged and what to see to next, a tap from
/// the whole list.
struct PhoneTripTasksCard: View {
    let trip: SharedTrip
    let canEdit: Bool
    let now: Date
    let open: () -> Void

    @FetchRequest private var tasks: FetchedResults<SharedTripTask>

    init(trip: SharedTrip, canEdit: Bool, now: Date, open: @escaping () -> Void) {
        self.trip = trip
        self.canEdit = canEdit
        self.now = now
        self.open = open
        _tasks = FetchRequest(fetchRequest: SharedTripTask.fetch(of: trip))
    }

    var body: some View {
        let board = TripTaskBoard(tasks)
        switch TripTaskCardState.of(isEmpty: board.isEmpty, phase: trip.dates.phase(asOf: now), canEdit: canEdit) {
        case .hidden:
            EmptyView()
        case .add:
            Button(action: open) {
                RowCard { LookRow("Add something to arrange", systemImage: "checklist") }
            }
            .buttonStyle(.pressable)
        case .list:
            Button(action: open) { summary(board, today: TripDay(now)) }
                .buttonStyle(.pressable)
                .accessibilityElement(children: .combine)
                .accessibilityHint("Opens the list")
        }
    }

    private func summary(_ board: TripTaskBoard, today: TripDay) -> some View {
        let overdue = board.overdueCount(on: today)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(board.headline)
                    .lookFont(17, .semibold, tracking: -0.2)
                    .foregroundStyle(Look.ink)
                Spacer(minLength: 0)
                if overdue > 0 {
                    Text("\(overdue) overdue")
                        .lookFont(15, .medium, relativeTo: .subheadline)
                        .foregroundStyle(Look.red)
                }
            }
            ProgressSegments(board.progress)
            ForEach(board.next(2)) { entry in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(entry.title)
                        .foregroundStyle(Look.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let due = entry.dueText(on: today) {
                        Text(due).foregroundStyle(entry.isOverdue(on: today) ? Look.red : Look.secondary)
                    }
                }
                .lookFont(15, relativeTo: .subheadline)
                .multilineTextAlignment(.leading)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lookCard()
        .contentShape(.rect(cornerRadius: Look.corner))
    }
}

/// "3 to arrange" on a trip that hasn't started, in the trip list and the
/// Mac's grid. With a fetch of its own: ticking a task never touches the trip,
/// so a row watching only the trip kept the old count.
struct TripToArrangeLabel: View {
    let trip: SharedTrip
    let now: Date

    @FetchRequest private var tasks: FetchedResults<SharedTripTask>

    init(trip: SharedTrip, now: Date) {
        self.trip = trip
        self.now = now
        _tasks = FetchRequest(fetchRequest: SharedTripTask.fetch(of: trip))
    }

    var body: some View {
        let left = TripTaskBoard(tasks).open.count
        if !trip.isGone, let text = TripOverview.toArrange(count: left, phase: trip.dates.phase(asOf: now)) {
            // Not a Label: a list gives a Label's icon a column of its own
            // and starts the row's separator after it.
            HStack(spacing: 4) {
                Image(systemName: "checklist")
                    .accessibilityHidden(true)
                Text(text)
                    .monospacedDigit()
            }
        }
    }
}
