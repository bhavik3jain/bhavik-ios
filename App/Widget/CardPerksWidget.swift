import Core
import SwiftUI
import WidgetKit

/// Finance's card perks on their own: what to use before it resets. On the
/// Lock Screen too, where it's only how many, and the next one.
struct CardPerksWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CardPerks", provider: CardPerksProvider()) { entry in
            CardPerksWidgetView(entry: entry)
                .containerBackground(.background, for: .widget)
                .widgetURL(TrackerLink.url(CardPerksProvider.id))
        }
        .configurationDisplayName("Card Perks")
        .description("Credits to use before they reset.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct CardPerksEntry: TimelineEntry {
    let date: Date
    /// Nil until the app has been opened, or once it hasn't been for a week.
    let item: TrackersEntry.Item?
}

struct CardPerksProvider: TimelineProvider {
    static let id = "perks"

    func placeholder(in context: Context) -> CardPerksEntry { Self.sample }

    func getSnapshot(in context: Context, completion: @escaping (CardPerksEntry) -> Void) {
        let entry = entry(at: .now, WidgetSnapshot.read(from: WidgetSnapshot.sharedFile))
        completion(context.isPreview && entry.item == nil ? Self.sample : entry)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CardPerksEntry>) -> Void) {
        let snapshot = WidgetSnapshot.read(from: WidgetSnapshot.sharedFile)
        let dates = [Date.now] + (snapshot?.changes(after: .now) ?? [])
        completion(Timeline(entries: dates.map { entry(at: $0, snapshot) }, policy: .never))
    }

    private func entry(at date: Date, _ snapshot: WidgetSnapshot?) -> CardPerksEntry {
        guard case .items(let items) = TrackersEntry(date: date, ids: [Self.id], snapshot: snapshot).content else {
            return CardPerksEntry(date: date, item: nil)
        }
        return CardPerksEntry(date: date, item: items.first)
    }

    /// Made up, for the widget gallery.
    private static let sample = CardPerksEntry(date: .now, item: .init(
        tracker: .init(
            id: id, name: "Card Perks", symbolName: "creditcard.fill",
            light: .init(red: 0.1, green: 0.5, blue: 0.35), dark: .init(red: 0.1, green: 0.5, blue: 0.35)
        ),
        detail: .init(headline: "2 to use soon", lines: [
            WidgetLine("Dining credit", value: "Jan 31"),
            WidgetLine("Ride credit", value: "Jan 31"),
            WidgetLine("Hotel credit", value: "Jun 30"),
        ], count: 2)
    ))
}

private struct CardPerksWidgetView: View {
    let entry: CardPerksEntry
    @Environment(\.widgetFamily) private var family

    private var count: Int { entry.item?.detail.count ?? 0 }
    private var headline: String { entry.item?.detail.headline ?? "Open Multitrack" }
    private var lines: [WidgetLine] { entry.item?.detail.lines ?? [] }

    var body: some View {
        switch family {
        case .accessoryInline:
            Label(headline, systemImage: "creditcard")
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Image(systemName: "creditcard").font(.caption)
                    Text(entry.item == nil ? "–" : "\(count)").font(.title2).fontWeight(.semibold)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Card perks: \(headline)")
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Label(headline, systemImage: "creditcard").font(.headline).lineLimit(1).widgetAccentable()
                ForEach(Array(lines.prefix(2).enumerated()), id: \.offset) { row($0.element) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        default:
            full
        }
    }

    private var full: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let item = entry.item {
                HStack(spacing: 6) {
                    TrackerIcon(tracker: item.tracker, size: 20)
                    Text("Card Perks").font(.caption).fontWeight(.semibold).foregroundStyle(.secondary)
                }
                Text(headline).font(.headline).lineLimit(1).minimumScaleFactor(0.8)
                if family == .systemSmall {
                    ForEach(Array(lines.prefix(2).enumerated()), id: \.offset) { stacked($0.element) }
                } else {
                    ForEach(Array(lines.prefix(family == .systemLarge ? 7 : 3).enumerated()), id: \.offset) { row($0.element).font(.caption) }
                }
            } else {
                Text("Open Multitrack").font(.headline)
                Text("Your card perks show here once you have.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// The day under the name: side by side, a small widget cut "Free checked
    /// bag" to "Free chec…".
    private func stacked(_ line: WidgetLine) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(line.text).font(.caption).lineLimit(1)
            Text(line.value).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }

    private func row(_ line: WidgetLine) -> some View {
        HStack(spacing: 6) {
            Text(line.text).lineLimit(1)
            Spacer(minLength: 4)
            Text(line.value).lineLimit(1).layoutPriority(1).foregroundStyle(.secondary)
        }
    }
}
