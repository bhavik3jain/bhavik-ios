import Foundation

/// Where a part of a recipe happens: the pan, the bowl, the instant pot.
///
/// Read out of the person's own words every time, never stored — except as a
/// correction they made themselves (`RecipeCorrections`), which keeps the raw
/// value. An unknown raw value there reads as "no correction".
public enum RecipePlace: String, CaseIterable, Identifiable, Sendable {
    case instantPot
    case pan
    case pot
    case bowl
    case stove
    case oven
    case microwave
    case chopper

    public var id: String { rawValue }

    /// The picker's name for it.
    public var displayName: String {
        switch self {
        case .instantPot: "Instant Pot"
        case .pan: "Pan"
        case .pot: "Pot"
        case .bowl: "Bowl"
        case .stove: "Stove"
        case .oven: "Oven"
        case .microwave: "Microwave"
        case .chopper: "Chopper"
        }
    }

    /// What VoiceOver says for the icon beside a recipe's name.
    public var spokenName: String {
        switch self {
        case .instantPot: "In the instant pot"
        case .pan: "In a pan"
        case .pot: "In a pot"
        case .bowl: "In a bowl"
        case .stove: "On the stove"
        case .oven: "In the oven"
        case .microwave: "In the microwave"
        case .chopper: "In the chopper"
        }
    }
}

/// One place named in a line, and where in the line.
struct RecipePlaceMention: Equatable, Sendable {
    let place: RecipePlace
    let range: NSRange
}

/// Finds places in what was typed. Whole words only: "potatoes" is not a pot,
/// "pancake" is not a pan, and "baking soda" is not the oven.
enum RecipePlaceFinder {
    /// One expression with a group per place, so "instant pot" is taken whole
    /// before "pot" gets a look at it.
    private static let expression = NSRegularExpression.recipe(
        #"(?<![\p{L}\p{N}])(?:"#
            + #"(insta(?:nt)?[\s-]?pots?|pressure[\s-]?cook(?:ers?|ing|ed)?|saut(?:é|é|ee|e)\s+mode)"#
            + #"|((?:frying[\s-]?)?pans?|woks?|skillets?|kad(?:h)?ais?|karahis?|tawas?)"#
            + #"|(pots?)"#
            + #"|(bowls?)"#
            + #"|(stoves?|stove[\s-]?tops?)"#
            + #"|(ovens?|bakes?|baked(?!\s+beans)|baking(?!\s+(?:soda|powder|paper)))"#
            + #"|(microwaves?|microwaved|microwaving)"#
            + #"|(choppers?|food[\s-]?processors?|blenders?|grinders?|grind|grinds|grinding)"#
            + #")(?![\p{L}\p{N}])"#
    )

    private static let order: [RecipePlace] = [.instantPot, .pan, .pot, .bowl, .stove, .oven, .microwave, .chopper]

    /// Frying names no place, but it's only ever done in a pan: enough for the
    /// little icon beside a recipe in the list, never enough to call a part of
    /// the note "the pan".
    private static let frying = NSRegularExpression.recipe(
        #"(?<![\p{L}\p{N}])(?:(?:stir|pan|deep|shallow)[\s-]?)?(?:fry|fries|frying)(?![\p{L}\p{N}])(?![\s-]?pans?)"#
    )

    static func mentions(in text: String) -> [RecipePlaceMention] {
        expression.matches(in: text, range: text.recipeNSRange).compactMap { match in
            for (index, place) in order.enumerated() where match.range(at: index + 1).location != NSNotFound {
                return RecipePlaceMention(place: place, range: match.range)
            }
            return nil
        }
    }

    /// The place a heading names: "In instant pot" is the instant pot. The
    /// first one, if it names two.
    static func place(inHeading title: String) -> RecipePlace? {
        mentions(in: title).first?.place
    }

    /// The last place the lines mention, for the recipe's icon in the list:
    /// where the dish ends up is what it's remembered by. A bowl only counts
    /// when there's nothing else, since most recipes mix something in one.
    static func lastPlace(inLines texts: [String]) -> RecipePlace? {
        var found: RecipePlace?
        var bowl = false
        for text in texts {
            var best: (location: Int, place: RecipePlace)?
            for mention in mentions(in: text) {
                if mention.place == .bowl {
                    bowl = true
                } else {
                    best = (mention.range.location, mention.place)
                }
            }
            if let fried = frying.matches(in: text, range: text.recipeNSRange).last,
               fried.range.location > (best?.location ?? -1) {
                best = (fried.range.location, .pan)
            }
            if let best { found = best.place }
        }
        return found ?? (bowl ? .bowl : nil)
    }
}

/// Reads "scrape bowl into pan" and "tip everything from bowl into pan": a line
/// that says what goes into what, naming both. Anything less certain says
/// nothing, because a joining line drawn on a guess is worse than none.
enum RecipeTransferFinder {
    private static let verb = NSRegularExpression.recipe(
        #"(?<!\p{L})(?:add|put|pour|mix|transfer|tip|empty|move|combine|stir|drop|throw|dump|return|bring|take|scrape|spoon|fold|place|use|toss|sprinkle|whisk)(?!\p{L})"#
    )
    private static let negation = NSRegularExpression.recipe(#"(?<!\p{L})(?:do\s+not|don['’]?t|never)(?!\p{L})"#)

    private static let article = #"(?:\s+(?:the|a|an|that|this|same|hot|warm|big|other|main)){0,2}"#

    /// "… bowl | content to | pan": a few words, no new instruction.
    private static let direct = NSRegularExpression.recipe(
        #"^(?:\s+(?!(?:and|then|add|put|pour|mix|to|into|in|on|fry|fried|roasted|seared)(?!\p{L}))[\p{L}'’-]+){0,3}\s+(to|into|in)"#
            + article + #"\s+$"#
    )
    /// "Mix in bowl | and add it to | pan": what's added is what's in the bowl.
    private static let mixedThenAdded = NSRegularExpression.recipe(
        #"^,?\s+(?:and|then|and\s+then)\s+(?:add|pour|put|transfer|tip|empty|move)(?:\s+(?:it|this|that|them|everything|all))?\s+(?:to|into|in)"#
            + article + #"\s+$"#
    )
    /// "add to | pan | everything from | bowl".
    private static let fromAfter = NSRegularExpression.recipe(#"^[^.;:!?]*\s+from"# + article + #"\s+$"#)
    private static let into = NSRegularExpression.recipe(#"(?<!\p{L})(?:to|into|in)"# + article + #"\s+$"#)

    static func transfer(in text: String) -> RecipeTransfer? {
        let mentions = RecipePlaceFinder.mentions(in: text)
        guard mentions.count >= 2, negation.firstMatch(in: text, range: text.recipeNSRange) == nil else { return nil }
        let full = text as NSString
        let hasVerb = verb.firstMatch(in: text, range: text.recipeNSRange) != nil

        for (first, second) in zip(mentions, mentions.dropFirst()) where first.place != second.place {
            let start = NSMaxRange(first.range)
            let between = full.substring(with: NSRange(location: start, length: second.range.location - start))
            let range = between.recipeNSRange

            if let match = direct.firstMatch(in: between, range: range) {
                let preposition = (between as NSString).substring(with: match.range(at: 1)).lowercased()
                // "bowl into pan" says it by itself; "pan in oven" needs someone
                // to be doing it, or "keep the pan in the oven" would count.
                if hasVerb || preposition == "into" { return RecipeTransfer(from: first.place, to: second.place) }
            }
            if mixedThenAdded.firstMatch(in: between, range: range) != nil {
                return RecipeTransfer(from: first.place, to: second.place)
            }
            let before = full.substring(to: first.range.location)
            if hasVerb, fromAfter.firstMatch(in: between, range: range) != nil,
               into.firstMatch(in: before, range: before.recipeNSRange) != nil {
                return RecipeTransfer(from: second.place, to: first.place)
            }
        }
        return nil
    }
}

/// What a line says goes where.
public struct RecipeTransfer: Equatable, Sendable {
    public let from: RecipePlace
    public let to: RecipePlace

    public init(from: RecipePlace, to: RecipePlace) {
        self.from = from
        self.to = to
    }
}

extension NSRegularExpression {
    /// A parser expression: case never matters in a note. The patterns are
    /// constants in this package, so one that doesn't compile is a bug here.
    static func recipe(_ pattern: String) -> NSRegularExpression {
        do {
            return try NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
        } catch {
            preconditionFailure("Bad recipe pattern \(pattern): \(error)")
        }
    }
}

extension String {
    var recipeNSRange: NSRange { NSRange(location: 0, length: utf16.count) }
}
