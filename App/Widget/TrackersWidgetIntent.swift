import AppIntents

/// The trackers to pick from when editing the widget. Raw values are the app's
/// `SelectedModule`'s: a new tracker needs a case here too. The names are
/// spelled out because App Intents reads them from the source as it builds.
enum TrackerChoice: String, AppEnum {
    case none
    case trips, explore, gym, tv, parcels, fuel, points, finance, recipes, todo, meals, fantasy

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Tracker"
    static let caseDisplayRepresentations: [TrackerChoice: DisplayRepresentation] = [
        .none: "None",
        .trips: "Trips",
        .explore: "Explore",
        .gym: "Gym",
        .tv: "TV",
        .parcels: "Orders",
        .fuel: "Fuel",
        .points: "Points",
        .finance: "Finance",
        .recipes: "Recipes",
        .todo: "To-Do",
        .meals: "Meals",
        .fantasy: "Fantasy",
    ]
}

/// Four pickers and not one list: a list can't be left shorter than the size
/// it's declared with. Finance isn't among the defaults, since it shows money.
struct TrackersWidgetIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Trackers"
    static let description = IntentDescription("Choose up to four trackers.")

    @Parameter(title: "First", default: .trips) var first: TrackerChoice
    @Parameter(title: "Second", default: .todo) var second: TrackerChoice
    @Parameter(title: "Third", default: .meals) var third: TrackerChoice
    @Parameter(title: "Fourth", default: .tv) var fourth: TrackerChoice

    /// In order, each once.
    var trackerIDs: [String] {
        var seen = Set<TrackerChoice>([.none])
        return [first, second, third, fourth].filter { seen.insert($0).inserted }.map(\.rawValue)
    }
}
