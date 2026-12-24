import Core
import CoreData
import SwiftUI

/// The week on the Mac: a card per day, each of which takes a to-do dragged
/// from another day or from At Some Point beside it.
///
/// Cards in a scroll view and not a `List`: a to-do can be let go on a whole
/// day, or between two of its rows, and a day with nothing on it has no row
/// for a list to drop on.
struct MacWeek: View {
    let board: TodoBoard
    let shelf: TodoShelf
    let canAdd: Bool
    let lists: [SharedTodoList]
    @Binding var presentation: TodoPresentation

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(board.days) { day in
                    MacDayCard(day: day, isCompact: board.isCompact(day), shelf: shelf, canAdd: canAdd, presentation: $presentation)
                        .id(day.day)
                }
                TodoSharingNote(lists: lists)
                    .padding(.top, 4)
            }
            .padding(20)
            .readableWidthInSidebar()
        }
        .refreshesFromCloud()
    }
}

private struct MacDayCard: View {
    let day: TodoBoard.Day
    let isCompact: Bool
    let shelf: TodoShelf
    let canAdd: Bool
    @Binding var presentation: TodoPresentation

    @Environment(\.managedObjectContext) private var context
    @Environment(\.todoPersistentContainer) private var container
    @State private var isTargeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TodoDayHeader(day: day, isCompact: isCompact)
            if !isCompact {
                if !day.overdue.isEmpty {
                    OverdueLabel()
                    ForEach(day.overdue) { entry in
                        if let item = shelf.item(entry) {
                            TodoItemRow(entry: entry, item: item, today: shelf.today, showsPlannedDay: true, presentation: $presentation)
                        }
                    }
                    Divider()
                }
                MacTodoRows(day: day.day, open: day.open, shelf: shelf, presentation: $presentation)
                ForEach(day.done) { entry in
                    if let item = shelf.item(entry) {
                        TodoItemRow(entry: entry, item: item, today: shelf.today, presentation: $presentation)
                    }
                }
                if canAdd { MacAddRow(day: day.day) }
            }
        }
        .todoCard(isTargeted: isTargeted)
        .todoDropTarget(isTargeted: $isTargeted) { item in
            TodoDesk(context: context, container: container).move(item, to: day.day)
        }
    }
}

/// Open to-dos that can be dragged into another order: one let go on a row
/// goes in front of it.
private struct MacTodoRows: View {
    let day: TodoDay?
    let open: [TodoEntry]
    let shelf: TodoShelf
    var offersToday = false
    @Binding var presentation: TodoPresentation

    var body: some View {
        ForEach(open) { entry in
            if let item = shelf.item(entry) {
                MacDropSlot(day: day, next: item) {
                    TodoItemRow(entry: entry, item: item, today: shelf.today, offersToday: offersToday, presentation: $presentation)
                }
            }
        }
    }
}

/// The add line, which is also where to let go of a to-do to put it last.
private struct MacAddRow: View {
    let day: TodoDay?

    var body: some View {
        MacDropSlot(day: day, next: nil) { AddTodoField(day: day) }
    }
}

private struct MacDropSlot<Content: View>: View {
    let day: TodoDay?
    let next: SharedTodoItem?
    @ViewBuilder let content: Content

    @Environment(\.managedObjectContext) private var context
    @Environment(\.todoPersistentContainer) private var container
    @State private var isTargeted = false

    var body: some View {
        content
            .overlay(alignment: .top) {
                if isTargeted {
                    Capsule()
                        .fill(TodoTrackerModule.accent.color)
                        .frame(height: 2)
                        .offset(y: -5)
                }
            }
            .todoDropTarget(isTargeted: $isTargeted) { item in
                TodoDesk(context: context, container: container).place(item, on: day, before: next)
            }
    }
}

/// At Some Point's to-dos: the Mac's whole screen for them, and the column
/// beside the week.
struct MacSomedayList: View {
    let someday: TodoSomeday
    let shelf: TodoShelf
    let canAdd: Bool
    @Binding var presentation: TodoPresentation
    @State private var showsDone = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            MacTodoRows(day: nil, open: someday.open, shelf: shelf, offersToday: true, presentation: $presentation)
            if canAdd { MacAddRow(day: nil) }
            if !someday.done.isEmpty {
                DisclosureGroup("Done", isExpanded: $showsDone) {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(someday.done) { entry in
                            if let item = shelf.item(entry) {
                                TodoItemRow(entry: entry, item: item, today: shelf.today, presentation: $presentation)
                            }
                        }
                    }
                    .padding(.top, 8)
                }
                .padding(.top, 4)
            }
        }
    }
}

struct MacSomedayColumn: View {
    let shelf: TodoShelf
    let canAdd: Bool
    @Binding var presentation: TodoPresentation

    @Environment(\.managedObjectContext) private var context
    @Environment(\.todoPersistentContainer) private var container
    @State private var isTargeted = false

    var body: some View {
        let someday = TodoSomeday(shelf.entries)
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("At Some Point")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                MacSomedayList(someday: someday, shelf: shelf, canAdd: canAdd, presentation: $presentation)
                Text(someday.open.isEmpty ? "Drag a to-do here to take it off its day." : "Drag one onto a day to plan it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: .infinity)
        .background(isTargeted ? AnyShapeStyle(TodoTrackerModule.accent.color.opacity(0.1)) : AnyShapeStyle(.clear))
        .todoDropTarget(isTargeted: $isTargeted) { item in
            TodoDesk(context: context, container: container).move(item, to: nil)
        }
    }
}

extension View {
    /// A day's card on the Mac, lit while a to-do is held over it.
    func todoCard(isTargeted: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let accent = TodoTrackerModule.accent.color
        return padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isTargeted ? AnyShapeStyle(accent.opacity(0.1)) : AnyShapeStyle(.background), in: shape)
            .overlay(shape.strokeBorder(isTargeted ? AnyShapeStyle(accent) : AnyShapeStyle(.separator.opacity(0.7))))
            .contentShape(shape)
    }
}
