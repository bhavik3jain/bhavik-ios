import Foundation

/// Which notifications Recipes should have waiting, worked out from its
/// timers and reminders alone.
///
/// iOS holds 64 for the whole app and drops the furthest silently. Finance's
/// month reminder has 12 of them, TV's episode alerts up to 25 and Meals' prep
/// reminders up to 16, so Recipes takes eight: the night-before reminders first, since nothing else will say
/// them, then the soonest rings.
public enum RecipeAlertPlanner {
    public static let timerPrefix = "recipes.timer."
    public static let nightBeforePrefix = "recipes.nightBefore."
    public static let maximumPending = 8

    public enum Moment: Equatable, Sendable {
        /// A timer: this instant, whatever the clock on the wall does.
        case at(Date)
        /// A reminder: eight in the evening by whatever clock the phone is on.
        case on(DateComponents)
    }

    public struct Alert: Equatable, Sendable {
        public let identifier: String
        public let title: String
        public let subtitle: String
        public let body: String
        public let moment: Moment
        /// Heard even with Recipes on screen.
        public let ringsOnScreen: Bool
        public let destination: RecipeDestination
    }

    /// Whether a pending notification is one of ours to take away.
    public static func isOurs(_ identifier: String) -> Bool {
        identifier.hasPrefix(timerPrefix) || identifier.hasPrefix(nightBeforePrefix)
    }

    public static func plan(
        timers: [CookTimer],
        reminders: [NightBeforeReminder],
        asOf now: Date = .now,
        calendar: Calendar = .current
    ) -> [Alert] {
        let evenings = reminders
            .compactMap { reminder in reminder.fireDate(calendar: calendar).map { (reminder: reminder, date: $0) } }
            .filter { $0.date > now }
            .sorted { $0.date < $1.date }
            .prefix(NightBeforeStore.maximumReminders)
            .map { item in
                Alert(
                    identifier: nightBeforePrefix + item.reminder.recipeURI,
                    title: "Start tonight for \(item.reminder.recipeName)",
                    subtitle: "",
                    body: item.reminder.words,
                    moment: .on(calendar.dateComponents([.year, .month, .day, .hour, .minute], from: item.date)),
                    ringsOnScreen: false,
                    destination: .recipe(item.reminder.recipeURI)
                )
            }

        let rings = timers
            .flatMap { timer in timer.ringDates(after: now).map { (timer: timer, index: $0.index, date: $0.date) } }
            .sorted { $0.date < $1.date }
            .prefix(maximumPending - evenings.count)
            .map { ring in
                let seconds = Int(ring.timer.rings[ring.index])
                return Alert(
                    identifier: "\(timerPrefix)\(ring.timer.id.uuidString).\(ring.index)",
                    title: "\(CookClock.long(seconds)) \(isOne(seconds) ? "is" : "are") up",
                    subtitle: ring.timer.recipeName,
                    body: ring.timer.lineText,
                    moment: .at(ring.date),
                    ringsOnScreen: true,
                    destination: .cooking(ring.timer.recipeURI, place: ring.timer.place)
                )
            }
        return rings + evenings
    }

    /// "1 minute is up", but "1 hour 30 minutes are up".
    private static func isOne(_ seconds: Int) -> Bool { [1, 60, 3_600].contains(seconds) }
}

/// Where a tapped notification goes inside Recipes: the string Core carries
/// from the notification to `RecipesRootView` without reading it.
public enum RecipeDestination: Equatable, Sendable {
    case recipe(String)
    /// The timer's own place (`CookTimer.place`), or a tap could only guess
    /// which of a recipe's timers had rung: "3-4 mins" ringing at 3 opened the
    /// line of the 20-minute one started after it.
    case cooking(String, place: String?)

    private static let recipePrefix = "recipes.recipe:"
    private static let cookingPrefix = "recipes.cook:"
    /// Between the recipe and the place. In neither: both are object URIs.
    private static let separator: Character = "|"

    public var string: String {
        switch self {
        case .recipe(let uri): Self.recipePrefix + uri
        case .cooking(let uri, let place): Self.cookingPrefix + uri + (place.map { "\(Self.separator)\($0)" } ?? "")
        }
    }

    /// Nil for another tracker's.
    public init?(_ string: String) {
        if string.hasPrefix(Self.recipePrefix) {
            self = .recipe(String(string.dropFirst(Self.recipePrefix.count)))
        } else if string.hasPrefix(Self.cookingPrefix) {
            let parts = string.dropFirst(Self.cookingPrefix.count).split(separator: Self.separator, maxSplits: 1)
            guard let uri = parts.first else { return nil }
            self = .cooking(String(uri), place: parts.count > 1 ? String(parts[1]) : nil)
        } else {
            return nil
        }
    }

    public var recipeURI: String {
        switch self {
        case .recipe(let uri), .cooking(let uri, _): uri
        }
    }
}
