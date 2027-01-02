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
    @State private var isAdding = false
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
                        // Not a safe area inset: with one, the list didn't know the
                        // keyboard was there, and a to-do low in the day was typed
                        // in behind it.
                        VStack(spacing: 0) {
                            weekBar(board, proxy: proxy)
                            phoneList(board, shelf: shelf, canAdd: canAdd)
                        }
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
            .moduleScreen()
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
                // The Mac types straight into the day; so can the phone, but the
                // way to add is where every other tracker has it too.
                if layout == .tabs, canAdd {
                    BarItem {
                        Button("New To-Do", systemImage: "plus") { isAdding = true }
                    }
                }
                BarItem(layout.secondaryToolbarPlacement) {
                    ShareTodoListButton()
                }
            }
        }
        .todoSheets($presentation)
        .sheet(isPresented: $isAdding) { NewTodoView() }
        .keepsCurrent($today)
    }

    // MARK: - Which week

    /// The phone's: the week's days under the title, where they stay put as
    /// the list scrolls. Tapping one goes to it.
    private func weekBar(_ board: TodoBoard, proxy: ScrollViewProxy) -> some View {
        VStack(spacing: 6) {
            HStack {
                pageButton("Previous Week", symbol: "chevron.left", to: week.previous)
                Spacer(minLength: 0)
                Text(TodoDayText.range(week))
                    .lookFont(15, .medium, relativeTo: .subheadline)
                    .monospacedDigit()
                    .foregroundStyle(Look.secondary)
                if week != currentWeek {
                    Button("This Week") { page(to: currentWeek) }
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                }
                Spacer(minLength: 0)
                pageButton("Next Week", symbol: "chevron.right", to: week.next)
            }
            TodoWeekStrip(days: board.days) { day in
                withAnimation { proxy.scrollTo(day, anchor: .top) }
            }
        }
        // Seven across have no room to grow past this, and it's always there.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .padding(.horizontal, Look.margin)
        .padding(.bottom, 8)
        .background(Look.page)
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
                .frame(minWidth: layout == .sidebar ? 32 : 44, minHeight: layout == .sidebar ? 32 : 44)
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
        ModuleList {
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
    @Environment(\.moduleLayout) private var layout
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize, layout == .tabs {
                VStack(alignment: .leading, spacing: 4) { parts }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 6) { parts }
            }
        }
        .font(layout == .sidebar || isCompact ? .subheadline : .headline)
        .foregroundStyle(style)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private var parts: some View {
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
                .lineLimit(1)
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                // Navy on the phone, like the chosen day above the list.
                .background(LayoutColor(phone: Look.chosen, mac: TodoTrackerModule.accent.color), in: .capsule)
        } else if isCompact {
            Text("Nothing")
                .foregroundStyle(.tertiary)
        }
    }

    private var style: AnyShapeStyle {
        if day.isToday { return AnyShapeStyle(LayoutColor(phone: Look.ink, mac: TodoTrackerModule.accent.color)) }
        return isCompact ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary)
    }
}

/// The phone's week at a glance: seven days, today's in navy, a dot under the
/// ones with something left to do.
private struct TodoWeekStrip: View {
    let days: [TodoBoard.Day]
    let open: (TodoDay) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(days) { day in
                Button { open(day.day) } label: { face(day) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(day.spoken)
            }
        }
    }

    private func face(_ day: TodoBoard.Day) -> some View {
        VStack(spacing: 4) {
            Text(TodoDayText.letter(day.day))
                .lookFont(12, .medium, relativeTo: .caption)
                .foregroundStyle(day.isToday ? Look.Tone.navy.secondary : Look.secondary)
            Text(TodoDayText.number(day.day))
                .lookFont(18, .semibold, relativeTo: .headline)
                .monospacedDigit()
                .foregroundStyle(day.isToday ? Color.white : day.isPast ? Look.secondary : Look.ink)
            Circle()
                .fill(!day.hasOpen ? Color.clear : !day.overdue.isEmpty ? Color(hex: 0xFF7B70) : day.isToday ? Color.white : Look.ink)
                .frame(width: 5, height: 5)
        }
        .padding(.vertical, 8)
        .frame(maxWidth: 46, minHeight: 60)
        .background(day.isToday ? Look.chosen : .clear, in: .rect(cornerRadius: 16, style: .continuous))
        .frame(maxWidth: .infinity)
        .contentShape(.rect)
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
            .foregroundStyle(.moduleWarning)
            .accessibilityAddTraits(.isHeader)
    }
}
