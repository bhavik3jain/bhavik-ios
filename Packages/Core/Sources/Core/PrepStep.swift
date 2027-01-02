import Foundation

/// Something a meal needs done ahead of it: thaw, soak, marinate, chop, or
/// anything in the person's own words, and when.
///
/// Here because a step is written on a recipe in Recipes and on an idea or a
/// planned meal in Meals, and no feature package imports another. Each record
/// keeps its own copy of its steps as one encoded string: CloudKit applies
/// records whole and in no order, so steps in rows of their own could arrive
/// without their meal, or a meal without its steps.
public struct PrepStep: Hashable, Identifiable, Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case thaw, soak, marinate, chop
        /// In the person's own words. What a kind added by a later version
        /// reads as, too.
        case other

        /// "Thaw".
        public var title: String {
            switch self {
            case .thaw: "Thaw"
            case .soak: "Soak"
            case .marinate: "Marinate"
            case .chop: "Prep"
            case .other: "Something Else"
            }
        }

        public var symbolName: String {
            switch self {
            case .thaw: "snowflake"
            case .soak: "drop"
            case .marinate: "clock.arrow.circlepath"
            case .chop: "carrot"
            case .other: "checklist"
            }
        }

        /// How a note says it, folded.
        fileprivate var stems: [String] {
            switch self {
            case .thaw: ["thaw", "defrost"]
            case .soak: ["soak"]
            case .marinate: ["marinat", "marinad"]
            case .chop: ["chop", "slice", "dice", "peel", "prep"]
            case .other: []
            }
        }
    }

    public enum Timing: Hashable, Sendable {
        /// By the clock: 8 PM the day before. Minutes are of the day.
        case clock(daysBefore: Int, minute: Int)
        /// So long before the meal, whenever that is.
        case before(minutes: Int)
    }

    /// Nobody thaws anything a month ahead, and a number this far out is a
    /// mistake or another version's.
    public static let maximumDaysBefore = 7
    public static let maximumMinutesBefore = 72 * 60

    /// What a tick is remembered by on this device.
    public var id: String
    public var kind: Kind
    /// What to do it to, "the beans", or for `.other` the whole of it.
    public var words: String
    public var timing: Timing

    public init(_ kind: Kind, _ words: String = "", _ timing: Timing, id: String = UUID().uuidString) {
        self.id = id
        self.kind = kind
        self.words = words
        self.timing = timing
    }

    public static let evening = 20 * 60
    public static let nightBefore = Timing.clock(daysBefore: 1, minute: evening)

    private var trimmedWords: String { words.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// "Soak the beans", "Thaw", "Take the butter out".
    public var title: String {
        guard !trimmedWords.isEmpty else { return kind == .other ? "Get started" : kind.title }
        return kind == .other ? trimmedWords : "\(kind.title) \(trimmedWords)"
    }

    /// Nothing said of what to do.
    public var isBlank: Bool { kind == .other && trimmedWords.isEmpty }

    /// The same job at the same time, whichever copy of it this is.
    public func isSame(as other: PrepStep) -> Bool {
        timing == other.timing && Self.folded(title) == Self.folded(other.title)
    }

    /// Another copy, for another meal.
    public func copied() -> PrepStep { PrepStep(kind, words, timing) }

    static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

// MARK: - In one tap

public extension PrepStep {
    /// What's picked from in one tap. Each is then the meal's to change.
    static var presets: [PrepStep] {
        [
            PrepStep(.thaw, "", nightBefore),
            PrepStep(.thaw, "", .clock(daysBefore: 0, minute: 8 * 60)),
            PrepStep(.soak, "", nightBefore),
            PrepStep(.soak, "", .before(minutes: 3 * 60)),
            PrepStep(.marinate, "", nightBefore),
            PrepStep(.marinate, "", .before(minutes: 2 * 60)),
            PrepStep(.chop, "", .before(minutes: 60)),
        ]
    }

    /// What a recipe's own note says has to start the night before: "soak
    /// beans overnight". Only ever offered.
    static func suggested(fromNightBefore lines: [String]) -> [PrepStep] {
        lines.compactMap { line in
            let text = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            let first = text.prefix { !$0.isWhitespace }
            let kind = Kind.allCases.first { $0 != .other && folded($0.title) == folded(String(first)) }
            return PrepStep(kind ?? .other, kind == nil ? text : String(text.dropFirst(first.count + 1)), nightBefore)
        }
    }

    /// Whether `text` already speaks of this job.
    func isSaid(in text: String) -> Bool {
        let text = Self.folded(text)
        if kind == .other { return !trimmedWords.isEmpty && text.contains(Self.folded(words)) }
        return kind.stems.contains { text.contains($0) }
    }
}

public extension [PrepStep] {
    /// Those of `steps` that aren't here yet.
    func missing(from steps: [PrepStep]) -> [PrepStep] {
        steps.filter { step in !contains { $0.isSame(as: step) } }
    }

    /// With copies of the ones it doesn't have.
    func adding(_ steps: [PrepStep]) -> [PrepStep] {
        self + missing(from: steps).map { $0.copied() }
    }

    /// Without the ones nobody finished writing.
    var written: [PrepStep] { filter { !$0.isBlank } }

    /// The same jobs in the same order, whichever copies they are.
    func isSame(as other: [PrepStep]) -> Bool {
        count == other.count && zip(self, other).allSatisfy { $0.isSame(as: $1) }
    }
}

// MARK: - When

extension PrepStep.Timing {
    /// "The night before at 8:00 PM", "3 hours before".
    public func text(calendar: Calendar = .current, locale: Locale = .current) -> String {
        switch self {
        case .before(let minutes):
            return "\(Self.duration(minutes)) before"
        case .clock(let days, let minute):
            let time = ClockTime.text(minute, calendar: calendar, locale: locale)
            return switch days {
            case ...0: "The same day at \(time)"
            case 1: "The \(minute >= 17 * 60 ? "night" : "day") before at \(time)"
            default: "\(days) days before at \(time)"
            }
        }
    }

    /// "1 hour 30 minutes".
    public static func duration(_ minutes: Int) -> String {
        let (hours, rest) = (minutes / 60, minutes % 60)
        let parts = [hours > 0 ? counted(hours, "hour") : nil, rest > 0 || hours == 0 ? counted(rest, "minute") : nil]
        return parts.compactMap { $0 }.joined(separator: " ")
    }

    /// The moment it comes to for a meal on the day starting at `day`. Nil
    /// when it counts back from a meal with no time.
    ///
    /// A clock time is that time on the wall, and an amount of time really is
    /// that long: eight hours before breakfast is eight hours' soaking, on the
    /// night the clocks go forward as well.
    public func date(mealDay day: Date, mealMinute: Int?, calendar: Calendar) -> Date? {
        switch self {
        case .clock(let days, let minute):
            return calendar.date(byAdding: .day, value: -days, to: day).flatMap { ClockTime.date(minute, on: $0, calendar: calendar) }
        case .before(let minutes):
            return mealMinute.flatMap { ClockTime.date($0, on: day, calendar: calendar) }?.addingTimeInterval(TimeInterval(-minutes * 60))
        }
    }
}

/// A time of day as minutes since midnight, which is how one is stored: a
/// `Date` is a moment, and 8 AM would have moved with the time zone.
public enum ClockTime {
    public static let range = 0..<(24 * 60)

    /// That time on the day `date` falls in. Where the clocks skip it, the
    /// first moment after.
    public static func date(_ minute: Int, on date: Date, calendar: Calendar = .current) -> Date? {
        guard range.contains(minute) else { return nil }
        let day = calendar.startOfDay(for: date)
        return calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: day, matchingPolicy: .nextTime)
    }

    public static func minute(of date: Date, calendar: Calendar = .current) -> Int {
        calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
    }

    /// "8:00 PM", or "20:00" for a reader who has it that way.
    public static func text(_ minute: Int, calendar: Calendar = .current, locale: Locale = .current) -> String {
        // A day on which no clock anywhere changes.
        var calendar = calendar
        calendar.timeZone = .gmt
        let date = Date(timeIntervalSinceReferenceDate: TimeInterval(minute * 60))
        var style = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar)
        style.timeZone = .gmt
        // The space before PM is a narrow one, which nothing else here uses.
        return date.formatted(style).replacingOccurrences(of: "\u{202F}", with: " ")
    }
}

// MARK: - Stored

/// Steps as the one string a record keeps.
public enum PrepStepCoding {
    private struct Stored: Codable {
        var i: String?
        var k: String?
        var w: String?
        /// Days before and minute of the day, or `b`, minutes before.
        var d: Int?
        var m: Int?
        var b: Int?
    }

    /// Nothing for no steps, so a meal without any keeps an empty string.
    public static func encode(_ steps: [PrepStep]) -> String {
        guard !steps.isEmpty else { return "" }
        let stored = steps.map { step in
            var stored = Stored(i: step.id, k: step.kind.rawValue, w: step.words.isEmpty ? nil : step.words)
            switch step.timing {
            case .clock(let days, let minute): (stored.d, stored.m) = (days, minute)
            case .before(let minutes): stored.b = minutes
            }
            return stored
        }
        let encoder = JSONEncoder()
        // The same steps are always the same text, so unchanged ones save nothing.
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(stored)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }

    private struct Lossy: Decodable {
        let stored: Stored?
        init(from decoder: any Decoder) throws { stored = try? Stored(from: decoder) }
    }

    /// Anything that can't be read is no steps, and never an error: the meal
    /// still shows. One that can't be among others that can is left out.
    public static func decode(_ text: String) -> [PrepStep] {
        guard !text.isEmpty, let all = try? JSONDecoder().decode([Lossy].self, from: Data(text.utf8)) else { return [] }
        return all.enumerated().compactMap { index, lossy in
            guard let stored = lossy.stored else { return nil }
            let timing: PrepStep.Timing
            if let minutes = stored.b, (0...PrepStep.maximumMinutesBefore).contains(minutes) {
                timing = .before(minutes: minutes)
            } else if let days = stored.d, let minute = stored.m,
                      (0...PrepStep.maximumDaysBefore).contains(days), ClockTime.range.contains(minute) {
                timing = .clock(daysBefore: days, minute: minute)
            } else {
                return nil
            }
            // Its place, when it has no name of its own: a new one on every
            // read would have lost its tick.
            return PrepStep(stored.k.flatMap(PrepStep.Kind.init) ?? .other, stored.w ?? "", timing, id: stored.i ?? "\(index)")
        }
    }
}
