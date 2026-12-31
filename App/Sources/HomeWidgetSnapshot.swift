#if os(iOS)
import Core
import SwiftUI
import UIKit
import WidgetKit

/// Hands the Home Screen widget (App/Widget) what the hub knows. HomeView
/// calls it as the app leaves the screen, which is the moment before anyone
/// can look at the widget.
@MainActor
enum HomeWidgetSnapshot {
    /// These say the same whatever the day, and add up years of fill-ups and
    /// transactions to say it, so they're worked out once and not seven times.
    private static let dateless: Set<SelectedModule> = [.explore, .parcels, .fuel, .finance]

    static func save(asOf now: Date = .now, detail: (SelectedModule, Date) -> WidgetSnapshot.Detail) {
        // No App Group, no widget to write for: checked first, since working
        // out a week of twelve trackers isn't free.
        guard let file = WidgetSnapshot.sharedFile else { return }
        let fixed = Dictionary(uniqueKeysWithValues: dateless.map { ($0.rawValue, detail($0, now)) })
        let snapshot = WidgetSnapshot.make(trackers: SelectedModule.allCases.map(tracker), asOf: now) { tracker, moment in
            fixed[tracker.id]
                ?? SelectedModule(rawValue: tracker.id).map { detail($0, moment) }
                ?? .init(headline: "", lines: [])
        }
        if snapshot.write(to: file) { WidgetCenter.shared.reloadAllTimelines() }
    }

    private static func tracker(_ module: SelectedModule) -> WidgetSnapshot.Tracker {
        WidgetSnapshot.Tracker(
            id: module.rawValue,
            name: module.accent.name,
            symbolName: module.icon,
            light: rgb(module.accent.color, .light),
            dark: rgb(module.accent.color, .dark)
        )
    }

    private static func rgb(_ color: Color, _ style: UIUserInterfaceStyle) -> WidgetSnapshot.RGB {
        var (red, green, blue, alpha): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: style)).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return WidgetSnapshot.RGB(red: red, green: green, blue: blue)
    }
}
#endif
