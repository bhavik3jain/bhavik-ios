import Core
import CoreData
import SwiftUI

/// The week, day by day. A list on the phone; on the Mac cards, with At Some
/// Point beside them to drag from.
struct WeekScreen: View {
    @Environment(\.todoPersistentContainer) private var container
    @Environment(\.moduleLayout) private var layout

    @FetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \SharedTodoItem.createdAt, ascending: true)])
    private var itemResults: FetchedResults<SharedTodoItem>
    @FetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \SharedTodoList.createdAt, ascending: true)])
    private var listResults: FetchedResults<SharedTodoList>

    @State private var today = TodoDay(.now)
    /// The week paged to; nil follows today, so a week that ends while the
    /// app is open gives way to the next.
    @State private var paged: TodoWeek?
    @State private var presentation = TodoPresentation()
    @State private var hasScrolled = false
    @AppStorage("todo.showsSomeday") private var showsSomeday = true

    private var currentWeek: TodoWeek { TodoWeek(containing: today) }
    private var week: TodoWeek { paged ?? currentWeek }

    var body: some View {
        let shelf = TodoShelf(itemResults, today: today)
        let board = TodoBoard(shelf.entries, week: week, today: today)
        let canAdd = canAdd(to: listResults, in: container)
        NavigationStack {
            ScrollViewReader { proxy in
                Group {
                    if layout == .sidebar {
                        HStack(spacing: 0) {
                            MacWeek(board: board, shelf: shelf, canAdd: canAdd, lists: Array(listResults), presentation: $presentation)
                            if showsSomeday {
                                Divider()
                                MacSomedayColumn(shelf: shelf, canAdd: canAdd, presentation: $presentation)
                                    .frame(width: 280)
                            }
                        }
                    } else {
                        phoneList(board, shelf: shelf, canAdd: canAdd)
                            .safeAreaInset(edge: .top, spacing: 0) { weekBar }
                    }
                }
                .onAppear {
                    guard !hasScrolled else { return }
                    hasScrolled = true
                    scroll(proxy)
                }
                .onChange(of: week) {
                    // On the next turn: the new week's rows aren't there yet, so
                    // "This Week" came back to its Sunday and not to today.
                    Task { scroll(proxy) }
                }
            }
            .navigationTitle(board.isCurrentWeek ? "This Week" : "Week")
            .navigationBarTitleDisplayMode(.inline)
            .moduleSubtitle(TodoDayText.range(week))
            .toolbar {
                if layout == .sidebar {
                    ToolbarItemGroup(placement: .primaryAction) {
                        pagers
                        Button {
                            withAnimation { showsSomeday.toggle() }
                        } label: {
                            Label(showsSomeday ? "Hide At Some Point" : "Show At Some Point", systemImage: "sidebar.trailing")
                        }
                        .help(showsSomeday ? "Hide At Some Point" : "Show At Some Point")
                    }
                }
                ToolbarItem(placement: layout.secondaryToolbarPlacement) {
                    ShareTodoListButton()
                }
            }
        }
        .todoSheets($presentation)
        .keepsCurrent($today)
    }

    // MARK: - Which week

    /// The phone's: under the title, where it stays put as the days scroll.
    private var weekBar: some View {
        HStack {
            pageButton("Previous Week", symbol: "chevron.left", to: week.previous)
            Spacer()
            VStack(spacing: 2) {
                Text(TodoDayText.range(week))
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .monospacedDigit()
                if week != currentWeek {
                    Button("This Week") { page(to: currentWeek) }
                        .font(.caption)
                }
            }
            Spacer()
            pageButton("Next Week", symbol: "chevron.right", to: week.next)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }

    @ViewBuilder
    private var pagers: some View {
        pageButton("Previous Week", symbol: "chevron.left", to: week.previous)
        if week != currentWeek {
            Button("This Week") { page(to: currentWeek) }
        }
        pageButton("Next Week", symbol: "chevron.right", to: week.next)
    }

    private func pageButton(_ title: String, symbol: String, to week: TodoWeek) -> some View {
        Button { page(to: week) } label: {
            Label(title, systemImage: symbol)
                .labelStyle(.iconOnly)
                .frame(minWidth: 32, minHeight: 32)
                .contentShape(.rect)
        }
        .help(title)
    }

    private func page(to week: TodoWeek) {
        paged = week == currentWeek ? nil : week
    }

    /// To today, or to the start of a week it isn't in.
    private func scroll(_ proxy: ScrollViewProxy) {
        proxy.scrollTo(week.contains(today) ? today : week.start, anchor: .top)
    }

    // MARK: - The phone's list

    private func phoneList(_ board: TodoBoard, shelf: TodoShelf, canAdd: Bool) -> some View {
        List {
            ForEach(board.blocks, id: \.first?.day) { block in
                Section {
                    ForEach(block) { day in
                        // A row and not the section's header: scrolling to today
                        // stops at its first row, and left a header out of sight
                        // above it.
                        TodoDayHeader(day: day, isCompact: board.isCompact(day))
                            .id(day.day)
                        if !board.isCompact(day) {
                            TodoDayRows(day: day, shelf: shelf, canAdd: canAdd, presentation: $presentation)
                        }
                    }
                }
            }
            Section {} footer: { TodoSharingNote(lists: Array(listResults)) }
        }
        .refreshesFromCloud()
    }
}

/// Every to-do, as values to lay out and as the objects behind them.
struct TodoShelf {
    let entries: [TodoEntry]
    let today: TodoDay
    private let items: [String: SharedTodoItem]

    @MainActor
    init(_ results: some Sequence<SharedTodoItem>, today: TodoDay) {
        let alive = results.filter { !$0.isGone }
        self.today = today
        entries = TodoEntry.all(alive)
        items = Dictionary(alive.map { ($0.uri, $0) }, uniquingKeysWith: { first, _ in first })
    }

    func item(_ entry: TodoEntry) -> SharedTodoItem? { items[entry.id] }
    func items(_ entries: [TodoEntry]) -> [SharedTodoItem] { entries.compactMap(item) }
}

/// "Monday 21 Dec", with today's in the accent.
struct TodoDayHeader: View {
    let day: TodoBoard.Day
    /// A day gone by with nothing on it.
    var isCompact = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(TodoDayText.weekday(day.day))
                .fontWeight(isCompact ? .regular : .semibold)
            Text(TodoDayText.date(day.day))
                .fontWeight(.regular)
                // Not `.secondary`, which would be a faint version of today's accent.
                .foregroundStyle(Color.secondary)
            Spacer(minLength: 8)
            if day.isToday {
                Text("Today")
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(TodoTrackerModule.accent.color, in: .capsule)
            } else if isCompact {
                Text("Nothing")
                    .foregroundStyle(.tertiary)
            }
        }
        .font(.subheadline)
        .foregroundStyle(style)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var style: AnyShapeStyle {
        if day.isToday { return AnyShapeStyle(TodoTrackerModule.accent.color) }
        return isCompact ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary)
    }
}

/// One day's rows in the phone's list.
private struct TodoDayRows: View {
    let day: TodoBoard.Day
    let shelf: TodoShelf
    let canAdd: Bool
    @Binding var presentation: TodoPresentation

    @Environment(\.managedObjectContext) private var context
    @Environment(\.todoPersistentContainer) private var container

    var body: some View {
        if !day.overdue.isEmpty {
            OverdueLabel()
            ForEach(day.overdue) { row($0, isOverdue: true) }
        }
        ForEach(day.open) { entry in
            row(entry)
                .moveDisabled(!isEditable(entry))
        }
            .onMove { source, destination in
                TodoDesk(context: context, container: container)
                    .reorder(shelf.items(day.open), from: source, to: destination)
            }
        ForEach(day.done) { row($0) }
        if canAdd {
            AddTodoField(day: day.day)
        } else if day.isEmpty {
            Text("Nothing planned")
                .foregroundStyle(.secondary)
        }
    }

    /// A view-only to-do lifted and could be dropped, then went back unexplained.
    private func isEditable(_ entry: TodoEntry) -> Bool {
        shelf.item(entry).map(TodoDesk(context: context, container: container).isEditable) ?? false
    }

    @ViewBuilder
    private func row(_ entry: TodoEntry, isOverdue: Bool = false) -> some View {
        if let item = shelf.item(entry) {
            TodoItemRow(entry: entry, item: item, today: shelf.today, showsPlannedDay: isOverdue, presentation: $presentation)
        }
    }
}

struct OverdueLabel: View {
    var body: some View {
        Label("Overdue", systemImage: "exclamationmark.circle")
            .font(.caption)
            .fontWeight(.semibold)
            .foregroundStyle(.orange)
            .accessibilityAddTraits(.isHeader)
    }
}
