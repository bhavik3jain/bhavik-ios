import Core
import CoreData
import SwiftUI

enum TodoRowMetrics {
    static let checkWidth: CGFloat = 24
}

/// What a screen has open over it. One of these per screen, not per row: a
/// row goes when its to-do moves to another day, and would take its sheet along.
struct TodoPresentation {
    var editing: SharedTodoItem?
    var dating: SharedTodoItem?
}

/// One to-do, and everything that can be done to it from the list.
struct TodoItemRow: View {
    let entry: TodoEntry
    let item: SharedTodoItem
    let today: TodoDay
    /// Under Overdue: says which day it was planned for.
    var showsPlannedDay = false
    /// At Some Point's leading swipe also plans it for today.
    var offersToday = false
    @Binding var presentation: TodoPresentation

    @Environment(\.managedObjectContext) private var context
    @Environment(\.todoPersistentContainer) private var container
    @Environment(\.moduleLayout) private var layout
    @ScaledMetric(relativeTo: .body) private var ring: CGFloat = 22
    @State private var isChoosingPlace = false

    private var desk: TodoDesk { TodoDesk(context: context, container: container) }

    var body: some View {
        let isEditable = desk.isEditable(item)
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            check
            .disabled(!isEditable)
            .accessibilityLabel(entry.title)
            .accessibilityValue(entry.isDone ? "Done" : "Not done")
            .accessibilityHint(entry.isDone ? "Marks it not done" : "Checks it off")

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title)
                    .strikethrough(entry.isDone)
                    .foregroundStyle(entry.isDone ? .secondary : .primary)
                if !entry.notes.isEmpty {
                    Text(entry.notes)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                if showsPlannedDay, let day = entry.day {
                    Text("from \(TodoDayText.short(day))")
                        .font(.caption)
                        .foregroundStyle(.moduleWarning)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
            // A tap and not a Button: on the Mac a button keeps the mouse
            // press for itself, and the row couldn't be dragged by its title.
            .onTapGesture { presentation.editing = item }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { presentation.editing = item }
        }
        .swipeActions(edge: .leading) {
            if isEditable {
                Button(entry.isDone ? "Not Done" : "Done", systemImage: entry.isDone ? "arrow.uturn.backward" : "checkmark", action: toggle)
                    .tint(layout == .sidebar ? .green : Look.green)
                if offersToday, !entry.isDone {
                    Button("Today", systemImage: "sun.max") { go(.today(today)) }
                        .tint(layout.accent)
                }
            }
        }
        // A delete is final and isn't asked about, so a long swipe alone
        // doesn't do it.
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if isEditable {
                Button("Delete", systemImage: "trash", action: delete)
                    .tint(layout == .sidebar ? .red : Look.red)
                Button("Move", systemImage: "calendar") { isChoosingPlace = true }
                    .tint(layout.accent)
            }
        }
        .contextMenu {
            if isEditable {
                Button(entry.isDone ? "Mark Not Done" : "Mark Done", systemImage: entry.isDone ? "arrow.uturn.backward" : "checkmark.circle", action: toggle)
                Menu("Move", systemImage: "calendar") { places }
                Button("Edit", systemImage: "pencil") { presentation.editing = item }
                Divider()
                Button("Delete", systemImage: "trash", role: .destructive, action: delete)
            } else {
                // A view-only share: a menu that opened on nothing looked broken.
                Text("Shared with you · View only")
            }
        }
        // A swipe button can't open a menu, so the swipe's Move asks here.
        .confirmationDialog("Move “\(entry.title)”", isPresented: $isChoosingPlace, titleVisibility: .visible) { places }
        .draggableTodo(entry, enabled: isEditable)
    }

    /// A ring to tick: a 44 pt target on the phone, red for what's overdue.
    @ViewBuilder
    private var check: some View {
        if layout == .sidebar {
            Button(action: toggle) {
                Image(systemName: entry.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(entry.isDone ? AnyShapeStyle(.moduleAccent) : AnyShapeStyle(.secondary))
                    .frame(width: TodoRowMetrics.checkWidth)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
        } else {
            Button(action: toggle) {
                LookCheckMark(isDone: entry.isDone, ring: showsPlannedDay ? Look.red : nil)
                    .frame(width: ring, height: ring)
                    .padding(11)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .padding(-11)
            .frame(width: max(ring, TodoRowMetrics.checkWidth))
            .sensoryFeedback(.success, trigger: entry.isDone) { _, done in done }
            // A shape has no baseline: this one sits on the title's first line.
            .alignmentGuide(.firstTextBaseline) { [ring] in $0[VerticalAlignment.center] + ring * 0.27 }
        }
    }

    private var places: some View {
        ForEach(TodoMove.options(for: entry.day, today: today)) { place in
            Button(place.title(), systemImage: place.symbolName) { go(place) }
        }
    }

    private func go(_ place: TodoMove) {
        guard place != .chooseDate else {
            presentation.dating = item
            return
        }
        withAnimation { _ = desk.move(item, to: place.day) }
    }

    private func toggle() {
        withAnimation { desk.toggle(item) }
    }

    private func delete() {
        withAnimation { desk.delete(item) }
    }
}

// MARK: - The sheets

extension View {
    /// The editor and the date sheet a `TodoItemRow` asks for.
    func todoSheets(_ presentation: Binding<TodoPresentation>) -> some View {
        sheet(item: presentation.editing) { TodoEditorView(item: $0) }
            .sheet(item: presentation.dating) { TodoDateSheet(item: $0) }
    }
}

// MARK: - Dragging, on the Mac

extension View {
    /// Lets a to-do be dragged onto another day. Only on the Mac: on the phone
    /// a long press already opens the row's menu and picks it up to reorder.
    func draggableTodo(_ entry: TodoEntry, enabled: Bool) -> some View {
        modifier(TodoDraggable(entry: entry, enabled: enabled))
    }

    /// Takes a dragged to-do, saying how it's shown while one is over it.
    func todoDropTarget(isTargeted: Binding<Bool>, perform: @escaping (SharedTodoItem) -> Void) -> some View {
        modifier(TodoDropTarget(isTargeted: isTargeted, perform: perform))
    }
}

private struct TodoDraggable: ViewModifier {
    let entry: TodoEntry
    let enabled: Bool
    @Environment(\.moduleLayout) private var layout

    func body(content: Content) -> some View {
        if enabled, layout == .sidebar {
            content.draggable(TodoItemDrag(uri: entry.id)) {
                Label(entry.title, systemImage: "circle")
                    .padding(8)
                    .background(.background, in: RoundedRectangle(cornerRadius: 8))
            }
        } else {
            content
        }
    }
}

private struct TodoDropTarget: ViewModifier {
    @Binding var isTargeted: Bool
    let perform: (SharedTodoItem) -> Void

    @Environment(\.managedObjectContext) private var context
    @Environment(\.todoPersistentContainer) private var container

    func body(content: Content) -> some View {
        content.dropDestination(for: TodoItemDrag.self) { drags, _ in
            let desk = TodoDesk(context: context, container: container)
            let items = desk.items(for: drags).filter(desk.isEditable)
            guard !items.isEmpty else { return false }
            withAnimation { items.forEach(perform) }
            return true
        } isTargeted: {
            isTargeted = $0
        }
    }
}
