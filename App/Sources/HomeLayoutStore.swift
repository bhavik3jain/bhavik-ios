import Combine
import Core
import FinanceTracker
import Foundation

/// The four trackers on the phone's home screen, edited from Edit Home.
///
/// Kept the way `TrackerLayoutStore` is: synced through iCloud key-value
/// storage, mirrored to UserDefaults for the first frame. Under its own key,
/// not in `trackerLayout`: a build from before this would write that one back
/// without it.
@MainActor
final class HomeLayoutStore: ObservableObject {
    static let shared = HomeLayoutStore()

    private static let key = "homeLayout"
    private static let financeKey = "homeFinanceTile"

    @Published private(set) var layout: HomeLayout
    /// What Finance's tile shows. A value of its own, not in the layout: that's
    /// saved whole when Edit Home closes, and would put an old pick back.
    @Published private(set) var financeStyle: FinanceTileStyle

    private let defaults = UserDefaults.standard
    private let cloud = NSUbiquitousKeyValueStore.default
    private var observer: (any NSObjectProtocol)?

    private init() {
        layout = Self.decode(defaults.data(forKey: Self.key)) ?? .standard
        // Also how `-homeFinanceTile points` picks one for a single launch.
        financeStyle = defaults.string(forKey: Self.financeKey).flatMap(FinanceTileStyle.init) ?? .left
        #if DEBUG
        // `-HomeTiles meals,tv,gym,trips`: these four, for this launch only.
        if let tiles = defaults.string(forKey: "HomeTiles") {
            layout = HomeLayout(chosen: tiles.split(separator: ",").map(String.init))
            return
        }
        #endif
        // Also covers a change that arrived while the app wasn't running.
        adoptCloudValue()
        observer = NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: cloud,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.adoptCloudValue() }
        }
    }

    func save(_ updated: HomeLayout) {
        guard updated != layout, let data = try? JSONEncoder().encode(updated) else { return }
        layout = updated
        defaults.set(data, forKey: Self.key)
        cloud.set(data, forKey: Self.key)
    }

    func save(_ style: FinanceTileStyle) {
        guard style != financeStyle else { return }
        financeStyle = style
        defaults.set(style.rawValue, forKey: Self.financeKey)
        cloud.set(style.rawValue, forKey: Self.financeKey)
    }

    /// Mirrored to UserDefaults but not written back to iCloud, which would
    /// echo it to every other device as a fresh change.
    private func adoptCloudValue() {
        // One a newer build added is left alone: what's shown here stays.
        if let style = cloud.string(forKey: Self.financeKey).flatMap(FinanceTileStyle.init), style != financeStyle {
            financeStyle = style
            defaults.set(style.rawValue, forKey: Self.financeKey)
        }
        guard let data = cloud.data(forKey: Self.key), let incoming = Self.decode(data), incoming != layout else { return }
        layout = incoming
        defaults.set(data, forKey: Self.key)
    }

    private static func decode(_ data: Data?) -> HomeLayout? {
        data.flatMap { try? JSONDecoder().decode(HomeLayout.self, from: $0) }
    }
}
