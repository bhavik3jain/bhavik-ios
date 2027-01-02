import AppIntents
import Core
import SwiftUI
import WidgetKit

@main
struct MultitrackWidgets: WidgetBundle {
    var body: some Widget {
        TrackersWidget()
        CardPerksWidget()
    }
}

struct TrackersWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "Trackers", intent: TrackersWidgetIntent.self, provider: TrackersProvider()) { entry in
            TrackersWidgetView(entry: entry)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Trackers")
        .description("Up to four of your trackers at a glance.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct TrackersEntry: TimelineEntry {
    struct Item: Identifiable {
        let tracker: WidgetSnapshot.Tracker
        let detail: WidgetSnapshot.Detail
        var id: String { tracker.id }
    }

    enum Content {
        case items([Item])
        /// Every slot set to None.
        case nothingChosen
        /// The app hasn't been opened since the widget was added, or for a week.
        case needsApp
    }

    let date: Date
    let content: Content

    init(date: Date, content: Content) {
        self.date = date
        self.content = content
    }

    init(date: Date, ids: [String], snapshot: WidgetSnapshot?) {
        self.date = date
        guard !ids.isEmpty else {
            content = .nothingChosen
            return
        }
        guard let snapshot, let day = snapshot.day(at: date) else {
            content = .needsApp
            return
        }
        let items = ids.compactMap { id -> Item? in
            guard let tracker = snapshot.trackers.first(where: { $0.id == id }), let detail = day.details[id] else { return nil }
            return Item(tracker: tracker, detail: detail)
        }
        content = items.isEmpty ? .needsApp : .items(items)
    }

    /// Made up, for the widget gallery before there's anything real.
    static var sample: TrackersEntry {
        func item(_ id: String, _ name: String, _ symbol: String, _ color: WidgetSnapshot.RGB, _ headline: String, _ lines: [WidgetLine]) -> Item {
            Item(
                tracker: .init(id: id, name: name, symbolName: symbol, light: color, dark: color),
                detail: .init(headline: headline, lines: lines)
            )
        }
        return TrackersEntry(date: .now, content: .items([
            item("trips", "Trips", "suitcase.rolling.fill", .init(red: 0.13, green: 0.52, blue: 0.93), "Rome in 12 days",
                 [WidgetLine("Rome", value: "3 to arrange")]),
            item("todo", "To-Do", "checklist", .init(red: 0.35, green: 0.45, blue: 0.6), "2 today",
                 [WidgetLine("Buy stamps"), WidgetLine("Call the dentist")]),
            item("meals", "Meals", "fork.knife", .init(red: 0.45, green: 0.6, blue: 0.15), "Tonight: Tacos",
                 [WidgetLine("Lunch: Salad"), WidgetLine("Tomorrow: Pasta")]),
            item("tv", "TV", "tv.fill", .init(red: 0.42, green: 0.36, blue: 0.91), "4 episodes ready",
                 [WidgetLine("Sample Show", value: "4 ready")]),
        ]))
    }
}

struct TrackersProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> TrackersEntry { .sample }

    func snapshot(for configuration: TrackersWidgetIntent, in context: Context) async -> TrackersEntry {
        let snapshot = WidgetSnapshot.read(from: WidgetSnapshot.sharedFile)
        if context.isPreview, snapshot?.day(at: .now) == nil { return .sample }
        return TrackersEntry(date: .now, ids: configuration.trackerIDs, snapshot: snapshot)
    }

    /// One entry now and one for each day written ahead. The app asks for a
    /// new timeline whenever it writes something different.
    func timeline(for configuration: TrackersWidgetIntent, in context: Context) async -> Timeline<TrackersEntry> {
        let snapshot = WidgetSnapshot.read(from: WidgetSnapshot.sharedFile)
        let now = Date.now
        let dates = [now] + (snapshot?.changes(after: now) ?? [])
        return Timeline(
            entries: dates.map { TrackersEntry(date: $0, ids: configuration.trackerIDs, snapshot: snapshot) },
            policy: .never
        )
    }
}
