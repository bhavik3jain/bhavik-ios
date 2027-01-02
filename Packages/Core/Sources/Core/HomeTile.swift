import Foundation

/// What one tracker has to say on the home screen, at each of its tile's three
/// sizes and in a few words for More.
///
/// Made by the tracker's own package from its own data
/// (`<Module>TrackerModule.homeTile(…, asOf:)`), and drawn by `HomeTileView`.
/// Plain values, so what a tile says can be tested without drawing it.
public struct HomeTile: Equatable, Sendable {
    public enum Size: String, CaseIterable, Sendable {
        /// The dark card across the top.
        case top
        /// One of the two side by side.
        case small
        /// The low one across the bottom.
        case wide
    }

    public enum State: Equatable, Sendable {
        case active
        /// Used, but with nothing due.
        case quiet
        /// Nothing in it yet.
        case unused
    }

    public var state: State
    public var top: Content
    public var small: Content
    public var wide: Content
    /// "Lemon orzo tonight", "31.2 mpg".
    public var fact: String

    public init(_ state: State = .active, top: Content, small: Content, wide: Content, fact: String) {
        self.state = state
        self.top = top
        self.small = small
        self.wide = wide
        self.fact = fact
    }

    public func content(_ size: Size) -> Content {
        switch size {
        case .top: top
        case .small: small
        case .wide: wide
        }
    }

    public struct Figure: Equatable, Sendable {
        public var value: String
        public var unit: String

        public init(_ value: String, _ unit: String = "") {
            self.value = value
            self.unit = unit
        }
    }

    /// One size of a tile. What's empty isn't drawn.
    public struct Content: Equatable, Sendable {
        /// The line above everything: the tracker, or what this is ("Tonight").
        public var eyebrow: String
        /// Across from it: "2 done today".
        public var aside: String
        public var title: String
        public var subtitle: String
        /// The title is an amount: drawn as the tile's big number.
        public var isAmount: Bool
        /// The big number in the corner (at the bottom, on a small tile).
        public var figure: Figure?
        public var detail: Detail

        public init(
            eyebrow: String = "",
            aside: String = "",
            title: String = "",
            subtitle: String = "",
            isAmount: Bool = false,
            figure: Figure? = nil,
            detail: Detail = .none
        ) {
            self.eyebrow = eyebrow
            self.aside = aside
            self.title = title
            self.subtitle = subtitle
            self.isAmount = isAmount
            self.figure = figure
            self.detail = detail
        }
    }

    /// What fills the rest of it.
    public enum Detail: Equatable, Sendable {
        case none
        /// Names and what goes with them, under a line. A small tile shows the
        /// first, its name as a caption.
        case rows([Row])
        /// Things to tick off right there.
        case checks([Check], footer: String = "")
        /// Who's ahead, each with a bar.
        case leaders([Leader], footer: String = "")
        /// How far along, in pieces, over a row if there is one.
        case progress(LookProgress, row: Row? = nil)
        /// The same as dots, with a word for each end.
        case dots(LookProgress, done: String = "", left: String = "")
        /// The days of this week.
        case week([Day])
        /// The last few of something, the newest brightest.
        case bars([Double], caption: Figure? = nil)
        /// Spending against an even pace.
        case pace(Pace)
        case flight(Flight)
        case button(String, Action)
    }

    public struct Row: Equatable, Sendable {
        public var title: String
        public var value: String
        /// The value is the news and the title says what it is: "Tomorrow",
        /// "Mushroom tacos".
        public var emphasizesValue: Bool
        /// It's late.
        public var isLate: Bool

        public init(_ title: String, _ value: String = "", emphasizesValue: Bool = false, isLate: Bool = false) {
            self.title = title
            self.value = value
            self.emphasizesValue = emphasizesValue
            self.isLate = isLate
        }
    }

    public struct Check: Equatable, Identifiable, Sendable {
        /// What `Action.tick` carries back to the tracker.
        public var id: String
        public var title: String
        /// Across from it, where there's room: an episode's name.
        public var note: String
        public var isLate: Bool

        public init(id: String, _ title: String, note: String = "", isLate: Bool = false) {
            self.id = id
            self.title = title
            self.note = note
            self.isLate = isLate
        }
    }

    public struct Leader: Equatable, Identifiable, Sendable {
        public var id: String
        public var name: String
        public var value: String
        /// Of the leader's.
        public var fraction: Double

        public init(id: String, _ name: String, value: String, fraction: Double) {
            self.id = id
            self.name = name
            self.value = value
            self.fraction = fraction
        }
    }

    public struct Day: Equatable, Sendable {
        /// "M".
        public var initial: String
        public var isDone: Bool

        public init(_ initial: String, isDone: Bool) {
            self.initial = initial
            self.isDone = isDone
        }
    }

    /// A month's spending so far, to draw against spending evenly.
    public struct Pace: Equatable, Sendable {
        public struct Point: Equatable, Sendable {
            /// Of the month.
            public var x: Double
            /// Of the budget; over 1 is over it.
            public var y: Double

            public init(x: Double, y: Double) {
                self.x = x
                self.y = y
            }
        }

        public var points: [Point]
        public var isOver: Bool

        public init(points: [Point], isOver: Bool) {
            self.points = points
            self.isOver = isOver
        }

        public enum Meaning: Equatable, Sendable { case under, ahead, over }

        /// Ahead of an even pace isn't over budget, and isn't doing well
        /// either: it was drawn green beside "$2,955 ahead of an even pace".
        public var meaning: Meaning {
            if isOver { return .over }
            guard let last = points.last, last.y > last.x + 0.001 else { return .under }
            return .ahead
        }

        /// How much of the month, and of the budget, the chart covers: all of
        /// it, but in a month's first days only as far again as lets the
        /// spending so far be a line and not a sliver at the edge. Both by the
        /// same, so the even pace is still the diagonal.
        public var window: Double { min(1, max((points.last?.x ?? 1) * 3, 0.1)) }
    }

    public struct Flight: Equatable, Sendable {
        public var from: String
        public var departs: String
        public var to: String
        public var arrives: String

        public init(from: String, departs: String = "", to: String, arrives: String = "") {
            self.from = from
            self.departs = departs
            self.to = to
            self.arrives = arrives
        }
    }

    /// What tapping part of a tile does.
    public enum Action: Equatable, Sendable {
        /// Opens the tracker.
        case open
        /// Opens the tracker's editor. The string is the tracker's own, for
        /// one with more than one thing to add; empty is the usual one.
        case add(String = "")
        /// Ticks off a `Check`, by its id.
        case tick(String)
    }
}

public extension HomeTile {
    /// A tile with one thing to say and one thing to do: a tracker that's not
    /// been used yet, or has nothing due.
    static func prompt(
        _ state: State,
        name: String,
        title: String,
        message: String = "",
        smallMessage: String? = nil,
        button: String,
        shortButton: String? = nil,
        action: Action = .add(),
        fact: String
    ) -> HomeTile {
        HomeTile(
            state,
            top: Content(eyebrow: name, title: title, subtitle: message, detail: .button(button, action)),
            small: Content(eyebrow: name, title: title, subtitle: smallMessage ?? "", detail: .button(button, action)),
            wide: Content(title: title, subtitle: message, detail: .button(shortButton ?? button, action)),
            fact: fact
        )
    }
}

/// Days as tiles say them.
public enum TileDay {
    /// "Today", "Yesterday", "Tuesday", "12 January".
    public static func name(_ date: Date, asOf now: Date, calendar: Calendar = .current) -> String {
        switch distance(date, asOf: now, calendar: calendar) {
        case 0: "Today"
        case 1: "Tomorrow"
        case -1: "Yesterday"
        // Six days either way: seven ago has today's name.
        case -6...6: date.formatted(style(calendar).weekday(.wide))
        default: date.formatted(style(calendar).day().month(.wide))
        }
    }

    /// The same inside a sentence: "Filled yesterday", "on Tuesday".
    public static func inSentence(_ date: Date, asOf now: Date, calendar: Calendar = .current) -> String {
        let name = name(date, asOf: now, calendar: calendar)
        return abs(distance(date, asOf: now, calendar: calendar)) <= 1 ? name.lowercased() : "on \(name)"
    }

    /// "Friday 22 January".
    public static func long(_ date: Date, calendar: Calendar = .current) -> String {
        date.formatted(style(calendar).weekday(.wide).day().month(.wide))
    }

    private static func distance(_ date: Date, asOf now: Date, calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
    }

    private static func style(_ calendar: Calendar) -> Date.FormatStyle {
        Date.FormatStyle(locale: calendar.locale ?? .current, calendar: calendar, timeZone: calendar.timeZone)
    }
}
