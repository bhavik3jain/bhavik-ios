import Core
import CoreData
import SwiftUI

/// A trip's days: a strip to pick one, and that day's timeline.
struct TripPlanView: View {
    let trip: SharedTrip
    @Binding var selectedDay: Int
    let weather: [DayWeather]
    let present: (TripSheet) -> Void

    @Environment(\.managedObjectContext) private var modelContext
    @Environment(\.tripPersistentContainer) private var container

    /// What the swipe action's "Move to…" dialog is choosing a day for.
    @State private var moving: DayPlan.Entry?
    /// Whether an idea is being dragged over the plan, on the Mac — see
    /// `ItineraryDrop`.
    @State private var isDropTargeted = false
    @Environment(\.moduleLayout) private var layout

    // A read-only shared participant can't mark an item done, delete it or
    // move it — same gate `ItemEditorView`'s own "Mark as Done"/"Delete"
    // section already applies, so tapping, swiping or long-pressing this row
    // can't do the same mutation from a side door.
    private var canEdit: Bool {
        guard let container else { return true }
        return SharingStatusResolver.canEdit(trip, in: container)
    }

    var body: some View {
        // Once a minute, so the NOW line and "up next" keep moving while the
        // screen sits open.
        TimelineView(.everyMinute) { context in
            content(now: context.date)
        }
        // Mid-trip is exactly when a partner adds to today, and waiting on the
        // next automatic import was minutes.
        .refreshesFromCloud()
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        if layout == .sidebar {
            agenda(now: now)
        } else {
            singleDay(now: now)
        }
    }

    /// The Mac's plan: every day in one scrolling list, the strip above it
    /// jumping between them. One day at a time left most of a desktop window
    /// empty, and every look at tomorrow was a click.
    private func agenda(now: Date) -> some View {
        let dates = trip.dates
        let forecast = TripForecast.byDay(weather, dates: dates, asOf: now)
        let showsWeather = forecast.contains { $0 != nil }
        let day = min(max(selectedDay, 0), dates.dayCount - 1)
        let showsTasks = TripTaskCardState.of(
            isEmpty: (trip.tasks ?? []).isEmpty,
            phase: dates.phase(asOf: now),
            canEdit: canEdit
        ) != .hidden

        return ScrollViewReader { proxy in
            List {
                tasksCard(now: now)
                    .id(Self.tasksID)
                ForEach(0..<dates.dayCount, id: \.self) { index in
                    let plan = DayPlan(trip: trip, dayIndex: index)
                    let upNext = plan.upNext(asOf: now)
                    let nowLine = plan.nowLineIndex(asOf: now)
                    Section {
                        if plan.isEmpty {
                            Button {
                                present(.newItem(day: index))
                            } label: {
                                Label("Plan something", systemImage: "plus.circle")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        ForEach(Array(plan.timed.enumerated()), id: \.element.id) { position, entry in
                            if nowLine == position {
                                NowLine()
                            }
                            row(for: entry, in: plan, isUpNext: entry.id == upNext?.id)
                        }
                        if let nowLine, nowLine == plan.timed.count, !plan.timed.isEmpty {
                            NowLine()
                        }
                        if !plan.untimed.isEmpty {
                            if !plan.timed.isEmpty {
                                Text("Anytime")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                            ForEach(plan.untimed) { entry in
                                row(for: entry, in: plan, isUpNext: entry.id == upNext?.id)
                            }
                        }
                        if isDropTargeted, index == day {
                            DropHintRow(dayName: plan.isToday(asOf: now) ? "today" : "Day \(index + 1)")
                        }
                    } header: {
                        DayHeader(dates: dates, day: index, weather: forecast[safe: index] ?? nil, now: now)
                    }
                    .id(index)
                }

                if showsWeather {
                    Section {
                    } footer: {
                        WeatherAttributionView()
                    }
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                VStack(spacing: 0) {
                    DayStrip(dates: dates, forecast: forecast, selectedDay: $selectedDay, now: now)
                        .padding(.vertical, 8)
                    Divider()
                }
                .background(.bar)
            }
            // The first day is already at the top, under what's left to
            // arrange, which scrolling to it would push out of sight.
            .onAppear { if day > 0 { proxy.scrollTo(day, anchor: .top) } }
            .onChange(of: selectedDay) { _, newDay in
                withAnimation {
                    if newDay == 0, showsTasks {
                        proxy.scrollTo(Self.tasksID, anchor: .top)
                    } else {
                        proxy.scrollTo(newDay, anchor: .top)
                    }
                }
            }
            // A dragged idea lands on the day picked in the strip, the way
            // the phone's single day takes it.
            .modifier(PlanDropTarget(enabled: canEdit, isTargeted: $isDropTargeted) { drags in
                let moved = withAnimation { ItineraryDrop.move(drags, toDay: day, in: trip) }
                guard moved else { return false }
                try? modelContext.saveIfNeeded()
                trip.objectWillChange.send()
                return true
            })
            .confirmationDialog(
                "Move \(moving?.title ?? "") to…",
                isPresented: Binding { moving != nil } set: { if !$0 { moving = nil } },
                titleVisibility: .visible,
                presenting: moving
            ) { entry in
                moveButtons(for: entry, from: Self.dayIndex(of: entry), dates: dates, now: now)
            }
        }
    }

    private static let tasksID = "tasks"

    private func tasksCard(now: Date) -> some View {
        TripTasksCard(trip: trip, canEdit: canEdit, now: now) { present(.tasks) }
    }

    /// The day an entry sits on, for the agenda's "Move to…" dialog, which
    /// has no single selected day to take it from.
    private static func dayIndex(of entry: DayPlan.Entry) -> Int {
        switch entry {
        case .item(let item): item.dayIndex
        case .flight(let flight): flight.dayIndex
        }
    }

    private func singleDay(now: Date) -> some View {
        let dates = trip.dates
        let day = min(max(selectedDay, 0), dates.dayCount - 1)
        let plan = DayPlan(trip: trip, dayIndex: day)
        let forecast = TripForecast.byDay(weather, dates: dates, asOf: now)
        let upNext = plan.upNext(asOf: now)
        let nowLine = plan.nowLineIndex(asOf: now)
        let showsWeather = forecast.contains { $0 != nil }

        return List {
            tasksCard(now: now)

            Section {
                DayStrip(dates: dates, forecast: forecast, selectedDay: $selectedDay, now: now)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }

            Section {
                if plan.isEmpty {
                    Button {
                        present(.newItem(day: day))
                    } label: {
                        Label("Plan something for this day", systemImage: "plus.circle")
                    }
                }
                ForEach(Array(plan.timed.enumerated()), id: \.element.id) { index, entry in
                    if nowLine == index {
                        NowLine()
                    }
                    row(for: entry, in: plan, isUpNext: entry.id == upNext?.id)
                }
                if let nowLine, nowLine == plan.timed.count, !plan.timed.isEmpty {
                    NowLine()
                }
            } header: {
                DayHeader(dates: dates, day: day, weather: forecast[safe: day] ?? nil, now: now)
            }

            if !plan.untimed.isEmpty {
                Section(plan.isToday(asOf: now) ? "Anytime today" : "Anytime") {
                    ForEach(plan.untimed) { entry in
                        row(for: entry, in: plan, isUpNext: entry.id == upNext?.id)
                    }
                }
            }

            // Where a dragged idea will land: the end of the day, as "Move
            // to…" puts it. Shown only while one is over the plan, so it can't
            // be mistaken for a stop.
            if isDropTargeted {
                Section {
                    DropHintRow(dayName: plan.isToday(asOf: now) ? "today" : "Day \(day + 1)")
                }
            }

            if let flight = TripOverview.nextFlight(in: trip, asOf: now) {
                Section {
                    Button {
                        present(.flight(flight))
                    } label: {
                        NextFlightCard(flight: flight, dates: dates, now: now)
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(TripTrackerModule.accent.color.opacity(0.12))
                }
            }

            if showsWeather {
                Section {
                } footer: {
                    WeatherAttributionView()
                }
            }
        }
        // The list starts right under the trip's header, and a card first in it
        // sat flush against that. The day strip has room of its own above it.
        .contentMargins(.top, layout == .tabs ? 12 : nil, for: .scrollContent)
        .modifier(PlanDropTarget(enabled: layout == .sidebar && canEdit, isTargeted: $isDropTargeted) { drags in
            let moved = withAnimation { ItineraryDrop.move(drags, toDay: day, in: trip) }
            guard moved else { return false }
            try? modelContext.saveIfNeeded()
            trip.objectWillChange.send()
            return true
        })
        .confirmationDialog(
            "Move \(moving?.title ?? "") to…",
            isPresented: Binding { moving != nil } set: { if !$0 { moving = nil } },
            titleVisibility: .visible,
            presenting: moving
        ) { entry in
            moveButtons(for: entry, from: day, dates: dates, now: now)
        }
    }

    @ViewBuilder
    private func row(for entry: DayPlan.Entry, in plan: DayPlan, isUpNext: Bool) -> some View {
        switch entry {
        case .item(let item):
            TimelineRow(entry: entry, plan: plan, isUpNext: isUpNext, toggle: canEdit ? {
                withAnimation { item.toggleDone() }
                try? modelContext.saveIfNeeded()
            } : nil) {
                present(.item(item))
            }
            .swipeActions(edge: .leading) {
                if canEdit {
                    Button {
                        withAnimation { item.toggleDone() }
                        try? modelContext.saveIfNeeded()
                    } label: {
                        Label(item.isDone ? "Not done" : "Done", systemImage: item.isDone ? "arrow.uturn.backward" : "checkmark")
                    }
                    .tint(.green)
                }
            }
            .swipeActions(edge: .trailing) {
                if canEdit {
                    Button(role: .destructive) {
                        modelContext.delete(item)
                        try? modelContext.saveIfNeeded()
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                    moveSwipeButton(for: entry)
                }
            }
            .contextMenu { moveMenu(for: entry, in: plan) }
            .draggableItinerary(item, enabled: canEdit)
        case .flight(let flight):
            TimelineRow(entry: entry, plan: plan, isUpNext: isUpNext, toggle: nil) {
                present(.flight(flight))
            }
            .swipeActions(edge: .trailing) {
                if canEdit {
                    moveSwipeButton(for: entry)
                }
            }
            .contextMenu { moveMenu(for: entry, in: plan) }
        }
    }

    // MARK: Moving to another day

    // Moving something to another day used to mean opening it, or deleting it
    // and adding it again. A swipe can't hold a menu, so it asks in a dialog;
    // the context menu — the natural path on the Mac — lists the days inline.
    private func moveSwipeButton(for entry: DayPlan.Entry) -> some View {
        Button {
            moving = entry
        } label: {
            Label("Move", systemImage: "calendar")
        }
        .tint(.indigo)
    }

    @ViewBuilder
    private func moveMenu(for entry: DayPlan.Entry, in plan: DayPlan) -> some View {
        if canEdit {
            Menu {
                moveButtons(for: entry, from: plan.dayIndex, dates: plan.dates, now: .now)
            } label: {
                Label("Move to…", systemImage: "calendar")
            }
        }
    }

    /// One per other day — see `MoveToDayButtons`. A flight is always on a day,
    /// so it never gets Unassigned.
    private func moveButtons(for entry: DayPlan.Entry, from day: Int, dates: TripDates, now: Date) -> some View {
        let isItem = if case .item = entry { true } else { false }
        return MoveToDayButtons(dates: dates, current: .day(day), includesUnassigned: isItem && DayChoice.offersUnassigned, now: now) { choice in
            move(entry, to: choice)
        }
    }

    private func move(_ entry: DayPlan.Entry, to choice: DayChoice) {
        withAnimation {
            switch entry {
            case .item(let item): item.move(toDay: choice.dayIndex)
            case .flight(let flight): flight.move(toDay: choice.dayIndex, in: trip.dates)
            }
        }
        try? modelContext.saveIfNeeded()
    }
}

// MARK: - Day strip

/// One chip per day: weekday, date, and the day's weather — a dash until the day
/// is within the forecast.
struct DayStrip: View {
    let dates: TripDates
    let forecast: [DayWeather?]
    @Binding var selectedDay: Int
    let now: Date

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(0..<dates.dayCount, id: \.self) { index in
                        chip(index)
                            .id(index)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
            }
            .scrollIndicators(.hidden)
            .onAppear { proxy.scrollTo(selectedDay, anchor: .center) }
            .onChange(of: selectedDay) { _, day in
                withAnimation { proxy.scrollTo(day, anchor: .center) }
            }
        }
    }

    private func chip(_ index: Int) -> some View {
        let date = dates.date(forDay: index)
        let isSelected = index == selectedDay
        let isPast = dates.offset(of: now) > index
        let weather = forecast[safe: index] ?? nil
        let foreground: AnyShapeStyle = isSelected ? AnyShapeStyle(.white) : (isPast ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))

        return Button {
            selectedDay = index
        } label: {
            VStack(spacing: 3) {
                Text(date, format: .dateTime.weekday(.narrow))
                    .font(.caption2)
                    .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                Text(date, format: .dateTime.day())
                    .font(.body)
                    .fontWeight(isSelected ? .bold : .semibold)
                    .monospacedDigit()
                Group {
                    if let weather {
                        Image(systemName: weather.symbolName)
                            .symbolRenderingMode(isSelected ? .monochrome : .multicolor)
                    } else {
                        Image(systemName: "minus")
                            .foregroundStyle(.tertiary)
                    }
                }
                .font(.caption)
                .frame(height: 14)
                Text(weather.map { WeatherFormat.temperature($0.highCelsius) } ?? " ")
                    .font(.caption2)
                    .fontWeight(.semibold)
                    .monospacedDigit()
            }
            .foregroundStyle(foreground)
            .frame(width: 42, height: 78)
            .background(
                isSelected
                    ? AnyShapeStyle(TripTrackerModule.accent.color)
                    : (isPast ? AnyShapeStyle(.fill.secondary) : AnyShapeStyle(.background)),
                in: RoundedRectangle(cornerRadius: 12)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel(index: index, date: date, weather: weather))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func accessibilityLabel(index: Int, date: Date, weather: DayWeather?) -> String {
        var parts = ["Day \(index + 1)", date.formatted(.dateTime.weekday(.wide).month(.wide).day())]
        if let weather {
            parts.append("\(weather.summary), high \(WeatherFormat.temperature(weather.highCelsius))")
        }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Day header

struct DayHeader: View {
    let dates: TripDates
    let day: Int
    let weather: DayWeather?
    let now: Date

    var body: some View {
        HStack(spacing: 8) {
            if dates.offset(of: now) == day {
                Text("TODAY")
                    .font(.caption2)
                    .fontWeight(.bold)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(TripTrackerModule.accent.color, in: Capsule())
            } else {
                Text("DAY \(day + 1)")
                    .font(.caption2)
                    .fontWeight(.bold)
                    .foregroundStyle(TripTrackerModule.accent.color)
            }
            Text(dates.date(forDay: day), format: .dateTime.weekday(.abbreviated).day().month(.wide))
            Spacer()
            if let weather {
                Image(systemName: weather.symbolName)
                    .symbolRenderingMode(.multicolor)
                HStack(spacing: 0) {
                    Text(WeatherFormat.temperature(weather.highCelsius))
                        .foregroundStyle(.primary)
                    Text(" / \(WeatherFormat.temperature(weather.lowCelsius))")
                        .foregroundStyle(.secondary)
                }
                .monospacedDigit()
            }
        }
        .font(.footnote)
        .fontWeight(.semibold)
        .textCase(nil)
    }
}

// MARK: - Rows

struct TimelineRow: View {
    let entry: DayPlan.Entry
    let plan: DayPlan
    let isUpNext: Bool
    /// Nil for a flight: there is nothing to tick off.
    let toggle: (() -> Void)?
    let open: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .trailing, spacing: 1) {
                if let start = plan.start(of: entry) {
                    Text(ItineraryFormat.time(start))
                        .font(.subheadline)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                } else {
                    Text("—")
                        .font(.subheadline)
                        .foregroundStyle(.tertiary)
                }
                if case .item(let item) = entry, item.durationMinutes > 0 {
                    Text(ItineraryFormat.duration(minutes: item.durationMinutes))
                        .font(.caption2)
                }
            }
            .foregroundStyle(entry.isDone ? .secondary : .primary)
            .frame(width: TimelineMetrics.timeColumnWidth, alignment: .trailing)

            statusDot
                .padding(.top, 3)

            Button(action: open) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(entry.title)
                                .fontWeight(.semibold)
                                .strikethrough(entry.isDone)
                                .foregroundStyle(entry.isDone ? .secondary : .primary)
                            if isUpNext {
                                Text("UP NEXT")
                                    .font(.caption2)
                                    .fontWeight(.bold)
                                    .foregroundStyle(TripTrackerModule.accent.color)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(TripTrackerModule.accent.color.opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
                            }
                        }
                        if !subtitle.isEmpty {
                            Text(subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                    Spacer(minLength: 6)
                    Image(systemName: symbolName)
                        .font(.footnote)
                        .foregroundStyle(.tertiary)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private var statusDot: some View {
        let accent = TripTrackerModule.accent.color
        if let toggle {
            Button(action: toggle) {
                Group {
                    if entry.isDone {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.secondary)
                    } else if plan.start(of: entry) == nil {
                        Image(systemName: "circle")
                            .foregroundStyle(accent)
                    } else {
                        Image(systemName: "circle.fill")
                            .foregroundStyle(accent)
                    }
                }
                .font(.subheadline)
                .frame(width: 22, height: 22)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(entry.isDone ? "Mark not done" : "Mark done")
        } else {
            Image(systemName: "airplane.circle.fill")
                .font(.subheadline)
                .foregroundStyle(accent)
                .frame(width: 22, height: 22)
        }
    }

    private var subtitle: String {
        switch entry {
        case .item(let item):
            let parts = [item.detail, item.address].filter { !$0.isEmpty }
            if parts.isEmpty, item.startTime == nil { return "No set time" }
            return parts.joined(separator: " · ")
        case .flight(let flight):
            var parts: [String] = []
            if let arrives = flight.arrivesAt { parts.append("Arrives \(ItineraryFormat.time(arrives))") }
            if !flight.seat.isEmpty { parts.append("Seat \(flight.seat)") }
            if !flight.confirmationCode.isEmpty { parts.append(flight.confirmationCode) }
            return parts.joined(separator: " · ")
        }
    }

    private var symbolName: String {
        switch entry {
        case .item(let item): item.kind.symbolName
        case .flight: "airplane"
        }
    }
}

/// Shared by the entry rows and the NOW line so the two stay aligned.
enum TimelineMetrics {
    /// Wide enough for a 12-hour "12:30 PM". At 50pt, 12-hour locales wrapped
    /// the meridiem onto a second line — "9:30 A" over "M".
    static let timeColumnWidth: CGFloat = 66
}

struct NowLine: View {
    var body: some View {
        HStack(spacing: 6) {
            Text("NOW")
                .font(.caption2)
                .fontWeight(.bold)
                .frame(width: TimelineMetrics.timeColumnWidth, alignment: .trailing)
            Circle()
                .frame(width: 7, height: 7)
            Capsule()
                .frame(height: 2)
        }
        .foregroundStyle(TripTrackerModule.accent.color)
        .listRowSeparator(.hidden)
        .accessibilityLabel("Now")
    }
}

struct NextFlightCard: View {
    let flight: SharedFlight
    let dates: TripDates
    let now: Date

    var body: some View {
        let accent = TripTrackerModule.accent.color
        let day = flight.departsAt ?? dates.date(forDay: flight.dayIndex)
        let daysAway = max(0, dates.calendar.dateComponents([.day], from: dates.calendar.startOfDay(for: now), to: dates.calendar.startOfDay(for: day)).day ?? 0)

        HStack(spacing: 12) {
            Image(systemName: "airplane")
                .font(.title3)
                .foregroundStyle(accent)
            VStack(alignment: .leading, spacing: 2) {
                Text("NEXT FLIGHT · DAY \(flight.dayIndex + 1)")
                    .font(.caption2)
                    .fontWeight(.bold)
                    .foregroundStyle(accent)
                Text(flight.headline)
                    .font(.headline)
                Text(ItineraryFormat.flightWhen(flight, dates: dates))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 0) {
                switch daysAway {
                case 0:
                    Text("today")
                        .font(.subheadline)
                        .fontWeight(.bold)
                case 1:
                    Text("tomorrow")
                        .font(.subheadline)
                        .fontWeight(.bold)
                default:
                    Text("in")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(counted(daysAway, "day"))
                        .font(.subheadline)
                        .fontWeight(.bold)
                        .monospacedDigit()
                }
            }
            .foregroundStyle(accent)
        }
        .contentShape(.rect)
    }
}

// MARK: - Dropping ideas onto the plan

/// Accepts stops and ideas dragged onto a day's plan, on the Mac only — on the
/// phone there's no Ideas pane beside the plan to drag from.
private struct PlanDropTarget: ViewModifier {
    let enabled: Bool
    @Binding var isTargeted: Bool
    let perform: ([ItineraryItemDrag]) -> Bool

    func body(content: Content) -> some View {
        if enabled {
            content.dropDestination(for: ItineraryItemDrag.self) { drags, _ in
                perform(drags)
            } isTargeted: { targeted in
                withAnimation(.snappy) { isTargeted = targeted }
            }
        } else {
            content
        }
    }
}

/// The dashed slot at the end of the plan while an idea hovers over it.
struct DropHintRow: View {
    let dayName: String

    var body: some View {
        let accent = TripTrackerModule.accent.color
        HStack(spacing: 10) {
            Text("Drop")
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundStyle(accent)
                .frame(width: TimelineMetrics.timeColumnWidth, alignment: .trailing)
            Circle()
                .strokeBorder(accent.opacity(0.6), style: StrokeStyle(lineWidth: 2, dash: [3, 3]))
                .frame(width: 18, height: 18)
            Text("Drop an idea here to add it to \(dayName)")
                .font(.subheadline)
                .foregroundStyle(accent)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .listRowBackground(accent.opacity(0.06))
    }
}
