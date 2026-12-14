import Foundation

/// A stretch of a line that shows as more than plain words: an amount in
/// bold, a time as a timer chip, "overnight" as a moon chip. Only ever a
/// range into what was typed — the words themselves are never changed.
public struct RecipeMark: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case amount
        case time(RecipeTime)
        case nightBefore
    }

    public let kind: Kind
    public let range: Range<String.Index>

    public init(kind: Kind, range: Range<String.Index>) {
        self.kind = kind
        self.range = range
    }

    public var time: RecipeTime? {
        if case .time(let time) = kind { return time }
        return nil
    }
}

/// How long a time in a note says: "3-4 mins" is 180 to 240 seconds, and
/// "12 minutes" is 720 both ways.
public struct RecipeTime: Equatable, Hashable, Codable, Sendable {
    public let minSeconds: Int
    public let maxSeconds: Int

    public init(minSeconds: Int, maxSeconds: Int) {
        self.minSeconds = min(minSeconds, maxSeconds)
        self.maxSeconds = max(minSeconds, maxSeconds)
    }

    public var isRange: Bool { minSeconds != maxSeconds }

    /// "3 to 4 minute", for "Start 3 to 4 minute timer".
    public var spokenDuration: String {
        guard isRange else { return Self.spoken(maxSeconds) }
        for (size, unit) in [(3_600, "hour"), (60, "minute"), (1, "second")]
        where minSeconds % size == 0 && maxSeconds % size == 0 {
            return "\(minSeconds / size) to \(maxSeconds / size) \(unit)"
        }
        return "\(Self.spoken(minSeconds)) to \(Self.spoken(maxSeconds))"
    }

    private static func spoken(_ seconds: Int) -> String {
        var parts: [String] = []
        if seconds >= 3_600 { parts.append("\(seconds / 3_600) hour") }
        if seconds % 3_600 >= 60 { parts.append("\(seconds % 3_600 / 60) minute") }
        if seconds % 60 > 0 || parts.isEmpty { parts.append("\(seconds % 60) second") }
        return parts.joined(separator: " ")
    }
}

/// One run of a line, for drawing: all of a line's segments joined give the
/// line back exactly.
public struct RecipeSegment: Equatable, Sendable {
    public let text: String
    /// Nil for plain words.
    public let mark: RecipeMark?
}

/// Finds the amounts, times and nights in a line. When it isn't sure it
/// leaves the words plain: a wrong chip is a button that does the wrong
/// thing, and missing bold costs nothing.
enum RecipeMarkScanner {
    /// Soaking at least this long means starting the night before.
    static let overnightSoak = 6 * 3_600
    /// Longer than a day is not something to set a kitchen timer for.
    static let longestTimer = 24 * 3_600

    static func marks(in text: String) -> [RecipeMark] {
        guard !text.isEmpty else { return [] }
        var taken: [(range: NSRange, kind: RecipeMark.Kind?)] = []
        func isFree(_ range: NSRange) -> Bool {
            !taken.contains { NSIntersectionRange($0.range, range).length > 0 }
        }

        let nights = nightExpression.matches(in: text, range: text.recipeNSRange).map(\.range)
        for night in nights {
            taken.append((extended(night, in: text), .nightBefore))
        }

        let soaks = soakExpression.firstMatch(in: text, range: text.recipeNSRange) != nil
        for found in times(in: text) where isFree(found.range) {
            if soaks, found.time.minSeconds >= overnightSoak {
                taken.append((found.range, .nightBefore))
            } else if found.isHeadStart || found.time.maxSeconds > longestTimer || found.time.maxSeconds == 0 {
                // "One hour before friends arrive" is when, not how long. Kept
                // in the list with no kind, so it isn't taken for an amount.
                taken.append((found.range, nil))
            } else {
                taken.append((found.range, .time(found.time)))
            }
        }

        for range in amounts(in: text) where isFree(range) {
            taken.append((range, .amount))
        }

        return taken
            .compactMap { item -> RecipeMark? in
                guard let kind = item.kind, let range = Range(item.range, in: text) else { return nil }
                return RecipeMark(kind: kind, range: range)
            }
            .sorted { $0.range.lowerBound < $1.range.lowerBound }
    }

    /// Cuts `text` at its marks. Joined back together the pieces are `text`.
    static func segments(of text: String, marks: [RecipeMark]) -> [RecipeSegment] {
        var pieces: [RecipeSegment] = []
        var cursor = text.startIndex
        for mark in marks {
            if cursor < mark.range.lowerBound {
                pieces.append(RecipeSegment(text: String(text[cursor..<mark.range.lowerBound]), mark: nil))
            }
            pieces.append(RecipeSegment(text: String(text[mark.range]), mark: mark))
            cursor = mark.range.upperBound
        }
        if cursor < text.endIndex {
            pieces.append(RecipeSegment(text: String(text[cursor...]), mark: nil))
        }
        return pieces
    }

    // MARK: - Night before

    private static let nightExpression = NSRegularExpression.recipe(
        #"(?<![\p{L}\p{N}])(?:over[\s-]?n(?:ight|ite)|(?:the\s+)?(?:night\s+before|previous\s+night))(?![\p{L}\p{N}])"#
    )
    private static let soakExpression = NSRegularExpression.recipe(#"(?<!\p{L})soak(?:s|ed|ing)?(?!\p{L})"#)
    private static let orBefore = NSRegularExpression.recipe(#"\s+or\s+$"#)
    private static let orAfter = NSRegularExpression.recipe(#"^\s+or\s+"#)

    /// "7-8 hours or overnight" is one thing said two ways, so the moon takes
    /// in the hours beside it.
    private static func extended(_ night: NSRange, in text: String) -> NSRange {
        let full = text as NSString
        for time in timeExpression.matches(in: text, range: text.recipeNSRange).map(\.range) {
            if NSMaxRange(time) <= night.location {
                let gap = NSRange(location: NSMaxRange(time), length: night.location - NSMaxRange(time))
                let between = full.substring(with: gap)
                if let match = orBefore.firstMatch(in: between, range: between.recipeNSRange), match.range.length == gap.length {
                    return NSUnionRange(time, night)
                }
            } else if time.location >= NSMaxRange(night) {
                let gap = NSRange(location: NSMaxRange(night), length: time.location - NSMaxRange(night))
                let between = full.substring(with: gap)
                if let match = orAfter.firstMatch(in: between, range: between.recipeNSRange), match.range.length == gap.length {
                    return NSUnionRange(time, night)
                }
            }
        }
        return night
    }

    // MARK: - Times

    private struct FoundTime {
        let range: NSRange
        let time: RecipeTime
        /// "… before", "… ahead": how early, not how long.
        let isHeadStart: Bool
    }

    /// "1 1/2", "3/4", "1.5", "½", "1½".
    private static let number = #"(?:\d+\s+\d+/\d+|\d+/\d+|\d+(?:\.\d+)?[½¼¾⅓⅔⅛]?|[½¼¾⅓⅔⅛])"#
    /// Between the ends of a range: "3-4", "3 – 4", "3 to 4", "3 or 4".
    private static let through = #"(?:\s*[-–—]\s*|\s+(?:to|or)\s+)"#
    private static let timeWords: [String: Double] = [
        "a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8,
        "nine": 9, "ten": 10, "twelve": 12, "fifteen": 15, "twenty": 20, "thirty": 30, "forty": 40, "sixty": 60,
        "half an": 0.5, "half a": 0.5, "half": 0.5,
    ]
    private static let timeWord = #"(?:half\s+an?|half|an?|one|two|three|four|five|six|seven|eight|nine|ten|twelve|fifteen|twenty|thirty|forty|sixty)"#
    private static let hour = #"(?:hours?|hrs?|h)"#
    private static let minute = #"(?:minutes?|mins?|mnts?)"#
    private static let second = #"(?:seconds?|secs?)"#

    /// Groups: 1 from, 2 to, 3 unit, 4 the minutes after hours ("1 hour 30 mins").
    private static let timeExpression = NSRegularExpression.recipe(
        "(?<![\\p{L}\\p{N}./])(\(number)|\(timeWord)(?=\\s))(?:\(through)(\(number)|\(timeWord)(?=\\s)))?"
            + "(?:\\s+more)?[\\s-]*(\(hour)|\(minute)|\(second))(?![\\p{L}\\p{N}])"
            + "(?:\\s+(?:and\\s+)?(\(number))\\s*\(minute)(?![\\p{L}\\p{N}]))?"
    )
    /// "12 pressure cook": minutes, because that's all it can be.
    private static let pressureExpression = NSRegularExpression.recipe(
        "(?<![\\p{L}\\p{N}./])(\(number))(?:\(through)(\(number)))?(?=\\s+pressure[\\s-]?cook)"
    )
    private static let headStart = NSRegularExpression.recipe(#"^\s+(?:before|ahead|earlier|prior|ago|beforehand|in\s+advance)(?!\p{L})"#)

    private static func times(in text: String) -> [FoundTime] {
        let full = text as NSString
        var found: [FoundTime] = timeExpression.matches(in: text, range: text.recipeNSRange).compactMap { match in
            let unit = full.substring(with: match.range(at: 3)).lowercased()
            let size: Double = unit.hasPrefix("h") ? 3_600 : unit.hasPrefix("m") ? 60 : 1
            guard let from = value(full.substring(with: match.range(at: 1))) else { return nil }
            let to = match.range(at: 2).location == NSNotFound ? from : value(full.substring(with: match.range(at: 2))) ?? from
            var extra = 0.0
            var range = match.range
            if match.range(at: 4).location != NSNotFound {
                if size == 3_600 {
                    extra = (value(full.substring(with: match.range(at: 4))) ?? 0) * 60
                } else {
                    // "5 mins 10 mins": two times, not one. Give back the second.
                    range.length = NSMaxRange(match.range(at: 3)) - range.location
                }
            }
            let rest = full.substring(from: NSMaxRange(range))
            return FoundTime(
                range: range,
                time: RecipeTime(minSeconds: seconds(from * size + extra), maxSeconds: seconds(to * size + extra)),
                isHeadStart: headStart.firstMatch(in: rest, range: rest.recipeNSRange) != nil
            )
        }
        for match in pressureExpression.matches(in: text, range: text.recipeNSRange)
        where !found.contains(where: { NSIntersectionRange($0.range, match.range).length > 0 }) {
            guard let from = value(full.substring(with: match.range(at: 1))) else { continue }
            let to = match.range(at: 2).location == NSNotFound ? from : value(full.substring(with: match.range(at: 2))) ?? from
            found.append(FoundTime(
                range: match.range,
                time: RecipeTime(minSeconds: seconds(from * 60), maxSeconds: seconds(to * 60)),
                isHeadStart: false
            ))
        }
        return found
    }

    /// Whole seconds, and never a number big enough to trap turning into one:
    /// a note can hold "99999999999999999999 mins".
    private static func seconds(_ value: Double) -> Int {
        Int(min(max(value.rounded(), 0), 1_000_000_000))
    }

    private static let fractions: [Character: Double] = ["½": 0.5, "¼": 0.25, "¾": 0.75, "⅓": 1.0 / 3, "⅔": 2.0 / 3, "⅛": 0.125]

    /// "1 1/2" is 1.5, "½" is 0.5, "half an" is 0.5. Nil for a zero denominator.
    static func value(_ text: String) -> Double? {
        let words = text.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if let word = timeWords[words] { return word }
        var total = 0.0
        for part in words.split(separator: " ") {
            var part = String(part)
            if let last = part.last, let fraction = fractions[last] {
                total += fraction
                part.removeLast()
                if part.isEmpty { continue }
            }
            let sides = part.split(separator: "/")
            if sides.count == 2 {
                guard let top = Double(sides[0]), let bottom = Double(sides[1]), bottom != 0 else { return nil }
                total += top / bottom
            } else {
                guard let whole = Double(part) else { return nil }
                total += whole
            }
        }
        return total
    }

    // MARK: - Amounts

    private static let quantity = #"(?:\d+\s+\d+/\d+(?:st|nd|rd|th)?|\d+/\d+(?:st|nd|rd|th)?|\d+(?:\.\d+)?[½¼¾⅓⅔⅛]?|[½¼¾⅓⅔⅛])"#
    private static let quantityWord = #"(?:one|two|three|four|five|six|seven|eight|nine|ten|half)"#
    private static let adjective = #"(?:big|small|medium|large|heaped|level|full|whole|rounded|generous)"#
    private static let sized = #"(?:rock|lemon|marble|thumb|walnut|big|small|medium|large)[\s-]+siz(?:e|ed)"#
    private static let unit = #"(?:cups?|tbsps?|tbs|tablespoons?|tsps?|teaspoons?|spoons?|spoonfuls?|gms?|grams?|kgs?|mg|g|ml|l|lit(?:re|er)s?|oz|ounces?|lbs?|pounds?|cloves?|nos\.?|no\.|cubes?|cans?|tins?|pieces?|pcs?|inch(?:es)?|bunch(?:es)?|sprigs?|handfuls?|pinch(?:es)?|slices?|sticks?|packets?|packs?|jars?|bottles?|dash(?:es)?|drops?|leaf|leaves|stalks?|strands?|pints?|quarts?|glass(?:es)?|katoris?|knobs?)"#

    private static let amountExpressions: [NSRegularExpression] = [
        // "1/3rd cup", "6-7 cloves", "2 rock size", "1/2 cup packed", "half to 3/4 cup"
        .recipe("(?<![\\p{L}\\p{N}./])(?<!\\d,)(?:\(quantity)|\(quantityWord)(?=\\s))(?:\(through)(?:\(quantity)|\(quantityWord)(?=\\s)))?"
            + "[\\s-]*(?:\(adjective)\\s+)?(?:\(sized)|\(unit))(?![\\p{L}\\p{N}])(?:\\s+packed(?!\\p{L}))?"),
        // "a pinch", "a big spoon"
        .recipe("(?<![\\p{L}\\p{N}])an?\\s+(?:\(adjective)\\s+)?(?:pinch|cup|spoon|spoonful|teaspoon|tablespoon|tsp|tbsp|handful|bunch|dash|splash|drizzle|clove|can)(?!\\p{L})"),
        .recipe(#"(?<![\p{L}\p{N}])(?:a\s+)?little(?!\s+by\s+little)(?:\s+bit)?(?!\p{L})"#),
        .recipe(#"(?<![\p{L}\p{N}])(?:to\s+taste|as\s+required)(?!\p{L})"#),
        .recipe(#"(?<![\p{L}\p{N}])(?:a\s+)?few\s+(?:sprigs|leaves|cloves|pieces|drops|strands|cubes|slices|pinches|spoons)(?!\p{L})"#),
    ]

    /// A number with no unit: "3 potatoes", "1.5 tomatoes", "eggs 2".
    private static let bareExpression = NSRegularExpression.recipe(
        "(?<![\\p{L}\\p{N}./#])(?<!\\d,)(\(quantity))(?:\(through)(?:\(quantity)))?(?![\\p{L}\\p{N}%°/.]|,\\d)"
    )
    /// Words after a number that mean it isn't counting an ingredient.
    private static let notCounted: Set<String> = [
        "at", "on", "in", "to", "into", "and", "or", "for", "from", "by", "of", "then", "out", "is", "was", "with", "until",
        "till", "degree", "degrees", "deg", "c", "f", "celsius", "fahrenheit", "day", "days", "week", "weeks", "month",
        "months", "time", "times", "x", "whistle", "whistles", "people", "persons", "person", "servings", "stars", "percent",
        "hour", "hours", "min", "mins", "minute", "minutes", "sec", "secs", "seconds", "pressure", "way", "ways",
    ]
    /// Words before a number that make it a name or a setting: "Step 2", "oven 350".
    private static let named: Set<String> = [
        "step", "day", "part", "way", "no", "number", "oven", "gas", "mark", "page", "serves", "level", "setting", "heat",
        "at", "temp", "temperature", "version", "method", "recipe", "to", "high", "low", "medium",
    ]

    private static func amounts(in text: String) -> [NSRange] {
        var found: [NSRange] = []
        func add(_ range: NSRange) {
            if !found.contains(where: { NSIntersectionRange($0, range).length > 0 }) { found.append(range) }
        }
        for expression in amountExpressions {
            for match in expression.matches(in: text, range: text.recipeNSRange) { add(match.range) }
        }
        let full = text as NSString
        for match in bareExpression.matches(in: text, range: text.recipeNSRange) {
            let before = full.substring(to: match.range.location)
            let after = full.substring(from: NSMaxRange(match.range))
            if let last = before.split(whereSeparator: { !$0.isLetter }).last, before.last?.isWhitespace == true,
               named.contains(last.lowercased()) { continue }
            let next = after.drop(while: \.isWhitespace)
            if after.first?.isWhitespace == true, let first = next.first, first.isLetter {
                let word = next.prefix(while: \.isLetter).lowercased()
                if !notCounted.contains(word) { add(match.range) }
            } else if before.contains(where: \.isLetter), next.isEmpty || next.first == "(" || next.first == "," || next.first == ")" {
                // "eggs 2", "olives 2 (chopped)": the amount after the name.
                add(match.range)
            }
        }
        return found
    }
}
