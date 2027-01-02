import Core
import CoreData
import SwiftUI

/// The phone's Plan: the trip's days to pick from, and the picked one.
struct PhonePlanView: View {
    let trip: SharedTrip
    @Binding var selectedDay: Int
    let weather: [DayWeather]
    let now: Date
    let canEdit: Bool
    let present: (TripSheet) -> Void
    /// Ticks an item, or unticks it.
    let toggle: (SharedItineraryItem) -> Void
    let delete: (SharedItineraryItem) -> Void
    let move: (DayPlan.Entry, DayChoice) -> Void

    @Environment(\.openURL) private var openURL
    /// What the swipe action's "Move to…" dialog is choosing a day for.
    @State private var moving: DayPlan.Entry?
    /// The code the navy card last copied, so its button can say so for a
    /// moment.
    @State private var copied: String?

    var body: some View {
        let dates = trip.dates
        let day = min(max(selectedDay, 0), dates.dayCount - 1)
        let plan = DayPlan(trip: trip, dayIndex: day)
        let page = PlanPage(plan, asOf: now)
        let forecast = TripForecast.byDay(weather, dates: dates, asOf: now)
        let arrangesFirst = dates.phase(asOf: now) == .upcoming

        CardPage {
            PhoneDayStrip(dates: dates, forecast: forecast, selectedDay: $selectedDay, now: now)
            if arrangesFirst { tasks }
            heading(plan, weather: forecast[safe: day] ?? nil)
            if let lead = page.lead { leadCard(lead, page: page) }
            if plan.isEmpty {
                EmptyStateCard(
                    "Nothing planned yet",
                    message: canEdit ? "" : "Whoever shared this trip hasn't planned this day.",
                    button: "Plan something",
                    action: canEdit ? { present(.newItem(day: day)) } : nil
                )
            }
            if !page.timed.isEmpty {
                RowCard(inset: 0) {
                    ForEach(Array(page.timed.enumerated()), id: \.element.id) { index, entry in
                        if page.nowIndex == index { PhoneNowLine() }
                        row(entry, page: page)
                    }
                    if page.nowIndex == page.timed.count { PhoneNowLine() }
                }
            }
            if !page.anytime.isEmpty {
                CardGroup(plan.isToday(asOf: now) ? "Anytime today" : "Anytime") {
                    ForEach(page.anytime) { row($0, page: page) }
                }
            }
            if let flight = TripOverview.nextFlight(in: trip, asOf: now), flight.objectID != page.lead?.id {
                nextFlight(flight, dates: dates)
            }
            if !arrangesFirst { tasks }
            if forecast.contains(where: { $0 != nil }) {
                WeatherAttributionView().padding(.horizontal, 4)
            }
        }
        .confirmationDialog(
            "Move \(moving?.title ?? "") to…",
            isPresented: Binding { moving != nil } set: { if !$0 { moving = nil } },
            titleVisibility: .visible,
            presenting: moving
        ) { entry in
            moveButtons(entry, from: day, dates: dates)
        }
    }

    private var tasks: some View {
        PhoneTripTasksCard(trip: trip, canEdit: canEdit, now: now) { present(.tasks) }
    }

    // MARK: The day

    private func heading(_ plan: DayPlan, weather: DayWeather?) -> some View {
        let dates = plan.dates
        return VStack(alignment: .leading, spacing: 2) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    dayName(plan)
                    Spacer(minLength: 0)
                    weatherText(weather, dates: dates)
                }
                VStack(alignment: .leading, spacing: 2) {
                    dayName(plan)
                    weatherText(weather, dates: dates)
                }
            }
            Text(PlanPage.subtitle(plan, asOf: now))
                .lookFont(15, relativeTo: .subheadline)
                .foregroundStyle(Look.secondary)
        }
        .padding(.horizontal, 4)
        .padding(.top, 8)
    }

    private func dayName(_ plan: DayPlan) -> some View {
        Text(plan.isToday(asOf: now) ? "Today" : plan.dates.date(forDay: plan.dayIndex).formatted(.dateTime.weekday(.wide)))
            .lookFont(22, .bold, tracking: -0.5, relativeTo: .title2)
            .foregroundStyle(Look.ink)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private func weatherText(_ weather: DayWeather?, dates: TripDates) -> some View {
        Group {
            if let weather {
                Label {
                    Text("\(WeatherFormat.temperature(weather.highCelsius)) / \(WeatherFormat.temperature(weather.lowCelsius))")
                        .monospacedDigit()
                } icon: {
                    Image(systemName: weather.symbolName)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(weather.summary), high \(WeatherFormat.temperature(weather.highCelsius)), low \(WeatherFormat.temperature(weather.lowCelsius))")
            } else if trip.hasCoordinate, let from = TripForecast.availableFrom(for: dates, asOf: now) {
                Text("Forecast from \(from.formatted(.dateTime.day().month(.abbreviated)))")
            }
        }
        .lookFont(15, relativeTo: .subheadline)
        .foregroundStyle(Look.secondary)
    }

    // MARK: The navy card

    private func leadCard(_ entry: DayPlan.Entry, page: PlanPage) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Button { open(entry) } label: { LeadText(entry: entry, plan: page.plan, isNext: page.plan.isToday(asOf: now)) }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
            switch PlanPage.LeadAction.of(entry) {
            case .directions:
                SoftButton("Directions", fills: true) {
                    if case .item(let item) = entry { TripDirections.open(item, walking: false, openURL: openURL) }
                }
            case .copyCode(let code):
                SoftButton(copied == code ? "Copied" : "Copy \(code)", fills: true) { copy(code) }
            case nil:
                EmptyView()
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .navyCard()
        .contextMenu { menu(entry, from: page.plan.dayIndex, dates: page.plan.dates) }
    }

    private func copy(_ code: String) {
        UIPasteboard.general.string = code
        withAnimation { copied = code }
        Task {
            try? await Task.sleep(for: .seconds(2))
            if copied == code { withAnimation { copied = nil } }
        }
    }

    // MARK: Rows

    private func row(_ entry: DayPlan.Entry, page: PlanPage) -> some View {
        PhonePlanRow(
            entry: entry,
            time: page.plan.start(of: entry).map { ItineraryFormat.time($0) },
            toggle: canEdit && page.hasTicks ? item(entry).map { item in { toggle(item) } } : nil
        ) { open(entry) }
        .contextMenu { menu(entry, from: page.plan.dayIndex, dates: page.plan.dates) }
        .swipeActions(edge: .leading) {
            if canEdit, let item = item(entry) {
                Button(item.isDone ? "Not done" : "Done", systemImage: item.isDone ? "arrow.uturn.backward" : "checkmark") { toggle(item) }
                    .tint(Look.blue)
            }
        }
        .swipeActions(edge: .trailing) {
            if canEdit {
                if let item = item(entry) {
                    Button("Delete", systemImage: "trash", role: .destructive) { delete(item) }
                }
                Button("Move", systemImage: "calendar") { moving = entry }.tint(Look.ring)
            }
        }
    }

    private func nextFlight(_ flight: SharedFlight, dates: TripDates) -> some View {
        let day = flight.departsAt ?? dates.date(forDay: flight.dayIndex)
        let daysAway = dates.calendar.dateComponents([.day], from: dates.calendar.startOfDay(for: now), to: dates.calendar.startOfDay(for: day)).day ?? 0
        return CardGroup("Next flight") {
            Button { present(.flight(flight)) } label: {
                HStack(spacing: 14) {
                    LookIcon("airplane").frame(width: 26)
                    RowText(flight.headline, detail: ItineraryFormat.flightWhen(flight, dates: dates))
                    Text(TripOverview.countdown(days: daysAway))
                        .lookFont(15, .medium, relativeTo: .subheadline)
                        .foregroundStyle(Look.ink)
                }
                .padding(.vertical, 12)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: What can be done to one

    private func item(_ entry: DayPlan.Entry) -> SharedItineraryItem? {
        if case .item(let item) = entry { item } else { nil }
    }

    private func open(_ entry: DayPlan.Entry) {
        switch entry {
        case .item(let item): present(.item(item))
        case .flight(let flight): present(.flight(flight))
        }
    }

    @ViewBuilder
    private func menu(_ entry: DayPlan.Entry, from day: Int, dates: TripDates) -> some View {
        if canEdit {
            let item = item(entry)
            if let item {
                Button(item.isDone ? "Mark Not Done" : "Mark Done", systemImage: item.isDone ? "arrow.uturn.backward" : "checkmark.circle") { toggle(item) }
            }
            Menu("Move to…", systemImage: "calendar") { moveButtons(entry, from: day, dates: dates) }
            Button("Edit", systemImage: "pencil") { open(entry) }
            if let item {
                Divider()
                Button("Delete", systemImage: "trash", role: .destructive) { delete(item) }
            }
        }
    }

    /// One per other day — see `MoveToDayButtons`. A flight is always on a day,
    /// so it never gets Unassigned.
    private func moveButtons(_ entry: DayPlan.Entry, from day: Int, dates: TripDates) -> some View {
        MoveToDayButtons(dates: dates, current: .day(day), includesUnassigned: item(entry) != nil && DayChoice.offersUnassigned, now: now) { choice in
            move(entry, choice)
        }
    }
}

/// What the navy card says: the stop, and when.
private struct LeadText: View {
    let entry: DayPlan.Entry
    let plan: DayPlan
    let isNext: Bool
    @Environment(\.lookTone) private var tone
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        layout {
            VStack(alignment: .leading, spacing: 3) {
                if isNext {
                    Text("Up next")
                        .lookFont(15, relativeTo: .subheadline)
                        .foregroundStyle(tone.secondary)
                }
                Text(entry.title)
                    .lookFont(20, .semibold, tracking: -0.3, relativeTo: .title3)
                    .foregroundStyle(tone.ink)
                let detail = [entry.lengthText, entry.detailLine].filter { !$0.isEmpty }.joined(separator: " · ")
                if !detail.isEmpty {
                    Text(detail)
                        .lookFont(15, relativeTo: .subheadline)
                        .foregroundStyle(tone.secondary)
                        .lineLimit(3)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            if let start = plan.start(of: entry) {
                Text(ItineraryFormat.time(start))
                    .lookFont(24, .semibold, tracking: -0.7, relativeTo: .title2)
                    .monospacedDigit()
                    .foregroundStyle(tone.ink)
                    .lineLimit(1)
                    .layoutPriority(1)
            }
        }
        .contentShape(.rect)
    }
}

/// One stop: when, what, and a circle to tick once the trip is under way.
private struct PhonePlanRow: View {
    let entry: DayPlan.Entry
    /// Nil leaves the column out, under Anytime.
    let time: String?
    let toggle: (() -> Void)?
    let open: () -> Void

    /// Wide enough for a 12-hour "12:30 PM": narrower, and 12-hour locales
    /// wrapped the meridiem onto a second line — "9:30 A" over "M".
    @ScaledMetric(relativeTo: .callout) private var timeWidth: CGFloat = 72
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 12) {
            Button(action: open) {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                    : AnyLayout(HStackLayout(alignment: .center, spacing: 4))
                layout {
                    if let time {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(time)
                                .lookFont(16, .medium, relativeTo: .callout)
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                            if !entry.lengthText.isEmpty {
                                Text(entry.lengthText).lookFont(13, relativeTo: .footnote)
                            }
                        }
                        .foregroundStyle(Look.secondary)
                        .frame(width: typeSize.isAccessibilitySize ? nil : timeWidth, alignment: .leading)
                    }
                    RowText(entry.title, detail: entry.detailLine, isDone: entry.isDone)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityValue(entry.isDone ? "Done" : "")
            if let toggle {
                LookCheck(entry.isDone ? "Mark \(entry.title) not done" : "Mark \(entry.title) done", isDone: entry.isDone, action: toggle)
            }
        }
        .padding(.vertical, 12)
        .frame(minHeight: 66)
    }
}

private struct PhoneNowLine: View {
    var body: some View {
        HStack(spacing: 8) {
            Text("Now").lookFont(13, .semibold, relativeTo: .footnote)
            Capsule().frame(height: 2)
        }
        .foregroundStyle(Look.blue)
        .padding(.vertical, 8)
        .accessibilityElement()
        .accessibilityLabel("Now")
    }
}

/// The days across the top: the whole trip at once when it fits, a row to
/// scroll when it's longer than a week.
private struct PhoneDayStrip: View {
    let dates: TripDates
    let forecast: [DayWeather?]
    @Binding var selectedDay: Int
    let now: Date
    @ScaledMetric(relativeTo: .body) private var chipWidth: CGFloat = 46

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 2) {
                ForEach(0..<dates.dayCount, id: \.self) { index in
                    chip(index).frame(maxWidth: 62)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(0..<dates.dayCount, id: \.self) { chip($0).id($0) }
                    }
                }
                .scrollIndicators(.hidden)
                .onAppear { proxy.scrollTo(selectedDay, anchor: .center) }
                .onChange(of: selectedDay) { _, day in
                    withAnimation { proxy.scrollTo(day, anchor: .center) }
                }
            }
        }
    }

    private func chip(_ index: Int) -> some View {
        let date = dates.date(forDay: index)
        let isSelected = index == selectedDay
        let today = dates.offset(of: now)
        return Button { selectedDay = index } label: {
            VStack(spacing: 4) {
                Text(date, format: .dateTime.weekday(.narrow))
                    .lookFont(12, .medium, relativeTo: .caption)
                    .foregroundStyle(isSelected ? Look.Tone.navy.secondary : Look.secondary)
                Text(date, format: .dateTime.day())
                    .lookFont(18, .semibold)
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? .white : index < today ? Look.secondary : Look.ink)
                    // Today, when another day is open.
                    .overlay(alignment: .bottom) {
                        if index == today, !isSelected {
                            Circle().fill(Look.blue).frame(width: 5, height: 5).offset(y: 7)
                        }
                    }
            }
            .lineLimit(1)
            .frame(width: chipWidth)
            .padding(.vertical, 8)
            .frame(minHeight: 62)
            .background(isSelected ? Look.chosen : .clear, in: .rect(cornerRadius: 16, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label(index: index, date: date, weather: forecast[safe: index] ?? nil))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func label(index: Int, date: Date, weather: DayWeather?) -> String {
        var parts = ["Day \(index + 1)", date.formatted(.dateTime.weekday(.wide).month(.wide).day())]
        if dates.offset(of: now) == index { parts.insert("Today", at: 0) }
        if let weather {
            parts.append("\(weather.summary), high \(WeatherFormat.temperature(weather.highCelsius))")
        }
        return parts.joined(separator: ", ")
    }
}

