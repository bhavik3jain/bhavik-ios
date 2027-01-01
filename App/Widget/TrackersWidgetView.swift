import Core
import SwiftUI
import WidgetKit

struct TrackersWidgetView: View {
    let entry: TrackersEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch entry.content {
        case .nothingChosen:
            message("Choose Trackers", "Touch and hold, then Edit Widget.")
        case .needsApp:
            message("Open Multitrack", "Your trackers show here once you have.")
        case .items(let items):
            switch family {
            case .systemSmall: small(items)
            case .systemMedium: medium(items)
            default: large(items)
            }
        }
    }

    private func message(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    // A small widget is one tap target, so it opens a tracker only when it
    // shows just the one; otherwise it opens the app.
    @ViewBuilder
    private func small(_ items: [TrackersEntry.Item]) -> some View {
        if items.count == 1 {
            TrackerBlock(item: items[0], lineLimit: 3)
                .frame(maxHeight: .infinity, alignment: .top)
                .widgetURL(TrackerLink.url(items[0].id))
        } else {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(items) { item in
                    HStack(spacing: 8) {
                        TrackerIcon(tracker: item.tracker, size: 24)
                        Text(item.detail.headline)
                            .font(.caption)
                            .fontWeight(.medium)
                            .lineLimit(2)
                            .minimumScaleFactor(0.85)
                            .hidesMoney(item)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(item.tracker.name), \(item.detail.headline)")
                }
            }
        }
    }

    /// Side by side; three or four go two by two, with no room for lines.
    private func medium(_ items: [TrackersEntry.Item]) -> some View {
        let rows = stride(from: 0, to: items.count, by: 2).map { Array(items[$0..<min($0 + 2, items.count)]) }
        return VStack(spacing: 10) {
            ForEach(rows, id: \.first?.id) { row in
                HStack(alignment: .top, spacing: 14) {
                    ForEach(row) { item in
                        link(item) { TrackerBlock(item: item, lineLimit: rows.count == 1 ? 3 : 0) }
                    }
                    // Keeps a third one to its own half.
                    if row.count == 1, rows.count > 1 { Color.clear }
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
    }

    private func large(_ items: [TrackersEntry.Item]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(items) { item in
                if item.id != items.first?.id { Divider() }
                link(item) { TrackerBlock(item: item, lineLimit: items.count > 3 ? 2 : 3, isWide: true) }
                    .frame(maxHeight: .infinity, alignment: .top)
            }
        }
    }

    @ViewBuilder
    private func link(_ item: TrackersEntry.Item, @ViewBuilder label: () -> some View) -> some View {
        if let url = TrackerLink.url(item.id) {
            Link(destination: url, label: label)
        } else {
            label()
        }
    }
}

/// One tracker: its icon and name, its headline, and as many lines as fit.
private struct TrackerBlock: View {
    let item: TrackersEntry.Item
    let lineLimit: Int
    /// The headline goes at the end of the name's row instead of under it.
    var isWide = false

    var body: some View {
        VStack(alignment: .leading, spacing: isWide ? 3 : 4) {
            HStack(spacing: 6) {
                TrackerIcon(tracker: item.tracker, size: 20)
                Text(item.tracker.name)
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(isWide ? .primary : .secondary)
                    .lineLimit(1)
                    .layoutPriority(1)
                if isWide {
                    Spacer(minLength: 8)
                    headline.lineLimit(1)
                }
            }
            if !isWide { headline.lineLimit(2) }
            ForEach(Array(item.detail.lines.prefix(lineLimit).enumerated()), id: \.offset) { _, line in
                HStack(spacing: 6) {
                    Text(line.text).lineLimit(1)
                    Spacer(minLength: 4)
                    if !line.value.isEmpty {
                        Text(line.value).lineLimit(1).layoutPriority(1)
                    }
                }
                .font(isWide ? .caption : .caption2)
                .foregroundStyle(.secondary)
                .hidesMoney(item)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var headline: some View {
        Text(item.detail.headline)
            .font(isWide ? .caption : .footnote)
            .fontWeight(.semibold)
            .foregroundStyle(.primary)
            .minimumScaleFactor(0.85)
            .hidesMoney(item)
    }
}

private struct TrackerIcon: View {
    let tracker: WidgetSnapshot.Tracker
    let size: CGFloat
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        let rgb = colorScheme == .dark ? tracker.dark : tracker.light
        let color = Color(red: rgb.red, green: rgb.green, blue: rgb.blue)
        let isFullColor = renderingMode == .fullColor
        Image(systemName: tracker.symbolName)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(isFullColor ? .white : .primary)
            .frame(width: size, height: size)
            // A tinted Home Screen flattens colours, which made a white symbol
            // on a tile one solid square.
            .background(isFullColor ? color : .clear, in: .rect(cornerRadius: size * 0.26))
            .widgetAccentable()
            .accessibilityHidden(true)
    }
}

private extension View {
    /// Finance's figures are blanked out wherever iOS shows widgets while the
    /// phone is locked.
    func hidesMoney(_ item: TrackersEntry.Item) -> some View {
        privacySensitive(item.id == "finance")
    }
}
