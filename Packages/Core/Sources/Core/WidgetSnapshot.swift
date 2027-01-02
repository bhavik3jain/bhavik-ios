import Foundation

/// One line under a tracker's headline in the Home Screen widget: "Buy
/// stamps", or "Rome" with "Day 3" at the far end.
public struct WidgetLine: Codable, Equatable, Hashable, Sendable {
    public let text: String
    public let value: String

    public init(_ text: String, value: String = "") {
        self.text = text
        self.value = value
    }
}

/// Everything the Home Screen widget can show, written by the app and read by
/// the widget. The widget never opens a store: eleven of them, most syncing
/// with iCloud, won't fit in the 30 MB a widget is given.
///
/// It holds a week of days, each worked out as of that day, because the app
/// may not run again for a while: with today's alone, "3 today" still stood
/// there tomorrow.
public struct WidgetSnapshot: Codable, Equatable, Sendable {
    /// Red, green and blue from 0 to 1.
    public struct RGB: Codable, Equatable, Sendable {
        public let red: Double
        public let green: Double
        public let blue: Double

        public init(red: Double, green: Double, blue: Double) {
            self.red = red
            self.green = green
            self.blue = blue
        }
    }

    public struct Tracker: Codable, Equatable, Sendable, Identifiable {
        /// `SelectedModule`'s raw value, which the widget's own list of
        /// trackers and its links use too.
        public let id: String
        public let name: String
        public let symbolName: String
        public let light: RGB
        public let dark: RGB

        public init(id: String, name: String, symbolName: String, light: RGB, dark: RGB) {
            self.id = id
            self.name = name
            self.symbolName = symbolName
            self.light = light
            self.dark = dark
        }
    }

    public struct Detail: Codable, Equatable, Sendable {
        /// The hub row's own line.
        public let headline: String
        public let lines: [WidgetLine]
        /// How many things want doing, for a widget with room for a number and
        /// nothing else. Optional, or a file from before it couldn't be read.
        public let count: Int?

        public init(headline: String, lines: [WidgetLine], count: Int? = nil) {
            self.headline = headline
            self.lines = lines
            self.count = count
        }
    }

    public struct Day: Codable, Equatable, Sendable {
        public let start: Date
        /// By tracker id.
        public let details: [String: Detail]

        public init(start: Date, details: [String: Detail]) {
            self.start = start
            self.details = details
        }
    }

    public static let dayCount = 7

    public let trackers: [Tracker]
    /// Oldest first.
    public let days: [Day]
    /// When it stops being right: the end of the last day.
    public let expires: Date

    public init(trackers: [Tracker], days: [Day], expires: Date) {
        self.trackers = trackers
        self.days = days
        self.expires = expires
    }

    /// `detail` is asked for every tracker on each of the next `dayCount`
    /// days: as of `now` for today, and of the day's start after that.
    public static func make(
        trackers: [Tracker],
        asOf now: Date = .now,
        calendar: Calendar = .current,
        detail: (Tracker, Date) -> Detail
    ) -> WidgetSnapshot {
        let today = calendar.startOfDay(for: now)
        let starts = (0...dayCount).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
        let days = starts.prefix(dayCount).map { start in
            let moment = max(start, now)
            return Day(start: start, details: Dictionary(trackers.map { ($0.id, detail($0, moment)) }, uniquingKeysWith: { first, _ in first }))
        }
        return WidgetSnapshot(trackers: trackers, days: days, expires: starts.last ?? today)
    }

    /// The day `date` falls on, or nil once the snapshot has run out: a figure
    /// from last week is worse than being asked to open the app.
    public func day(at date: Date) -> Day? {
        guard date < expires else { return nil }
        return days.last { $0.start <= date }
    }

    /// When the widget has something new to draw after `now`: each later day,
    /// then the moment it runs out.
    public func changes(after now: Date) -> [Date] {
        (days.map(\.start) + [expires]).filter { $0 > now }
    }

    // MARK: - The file

    /// The App Group's folder, shared by the app and its widget. The group's
    /// name is in each one's Info.plist, since a Debug build has its own.
    public static var sharedFile: URL? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "AppGroupID") as? String, !group.isEmpty else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appending(path: "WidgetSnapshot.json")
    }

    /// Nil for a missing file, or one written by a build whose shape differs.
    public static func read(from file: URL?) -> WidgetSnapshot? {
        guard let file, let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    /// Whether there was anything new to write: iOS allows a widget only so
    /// many reloads a day.
    @discardableResult
    public func write(to file: URL?) -> Bool {
        guard let file, Self.read(from: file) != self, let data = try? JSONEncoder().encode(self) else { return false }
        return (try? data.write(to: file, options: .atomic)) != nil
    }
}

/// The widget's links: "multitrack://tracker/todo".
public enum TrackerLink {
    public static func url(_ id: String) -> URL? { URL(string: "multitrack://tracker/\(id)") }

    public static func trackerID(_ url: URL) -> String? {
        guard url.scheme == "multitrack", url.host() == "tracker" else { return nil }
        let id = url.lastPathComponent
        return id.isEmpty || id == "/" ? nil : id
    }
}
