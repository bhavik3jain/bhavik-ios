import AppIntents

/// The trackers to pick from when editing the widget. Raw values are the app's
/// `SelectedModule`'s: a new tracker needs a case here too. The names are
/// spelled out because App Intents reads them from the source as it builds.
///
/// `points` stays although there's no such tracker any more: a widget set to it
/// is still on somebody's Home Screen, and has to be readable to be ignored.
/// It isn't offered (`TrackerOptions`), and isn't turned into Finance, which
/// nobody asked to have their money shown by.
enum TrackerChoice: String, AppEnum {
    case none
    case trips, explore, gym, tv, parcels, fuel, points, finance, perks, recipes, todo, meals, fantasy

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Tracker"
    static let caseDisplayRepresentations: [TrackerChoice: DisplayRepresentation] = [
        .none: "None",
        .trips: "Trips",
        .explore: "Explore",
        .gym: "Gym",
        .tv: "TV",
        .parcels: "Orders",
        .fuel: "Fuel",
        .points: "Points (now in Finance)",
        .finance: "Finance",
        .perks: "Card Perks",
        .recipes: "Recipes",
        .todo: "To-Do",
        .meals: "Meals",
        .fantasy: "Fantasy",
    ]
}

struct TrackerOptions: DynamicOptionsProvider {
    func results() async throws -> [TrackerChoice] {
        TrackerChoice.allCases.filter { $0 != .points }
    }
}

/// Four pickers and not one list: a list can't be left shorter than the size
/// it's declared with. Finance isn't among the defaults, since it shows money.
struct TrackersWidgetIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Trackers"
    static let description = IntentDescription("Choose up to four trackers.")

    @Parameter(title: "First", default: .trips, optionsProvider: TrackerOptions()) var first: TrackerChoice
    @Parameter(title: "Second", default: .todo, optionsProvider: TrackerOptions()) var second: TrackerChoice
    @Parameter(title: "Third", default: .meals, optionsProvider: TrackerOptions()) var third: TrackerChoice
    @Parameter(title: "Fourth", default: .tv, optionsProvider: TrackerOptions()) var fourth: TrackerChoice

    /// In order, each once, without what isn't a tracker.
    var trackerIDs: [String] {
        var seen = Set<TrackerChoice>([.none, .points])
        return [first, second, third, fourth].filter { seen.insert($0).inserted }.map(\.rawValue)
    }
}
