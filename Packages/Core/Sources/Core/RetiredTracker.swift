import Foundation

/// Trackers that have become part of another one. Their ids are still out
/// there: in a notification not yet tapped, one of iCloud's alerts, a widget
/// left on a Home Screen.
///
/// A saved layout needs none of this. `TrackerLayout.resolved(against:)` drops
/// an id the app doesn't know.
public enum RetiredTracker {
    private static let successors = ["points": "finance"]

    /// The tracker to open for `id`: the one it became part of, or itself.
    public static func current(_ id: String) -> String {
        successors[id] ?? id
    }
}
