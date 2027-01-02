import Foundation

/// Whether what the model wrote about a meal says only what its facts do.
///
/// It may say what the meal is like. It may not state a figure, a day or a
/// name that isn't in the facts, or the opposite of one.
struct MealReasonCheck {
    let candidate: MealCandidate
    var people: [String] = []
    var dishes: [MealDish] = []

    static let maximumLength = 120

    func allows(_ reason: String) -> Bool {
        let words = Self.words(reason)
        guard !words.isEmpty, reason.count <= Self.maximumLength, !reason.contains(where: \.isNewline) else { return false }
        return figuresHold(words) && daysHold(words) && historyHolds(words) && namesHold(reason, words)
    }

    // MARK: - Figures

    private struct Figure: Equatable {
        let value: String
        /// The word after it: the 4 of "4 Tuesdays" isn't the 4 of "4 times".
        let unit: String
    }

    /// Whole facts' worth of figures at a time, in their own order: "had on
    /// the last 4 Tuesdays" keeps the 4 of "3 of the last 4 Tuesdays" and
    /// says something else.
    private func figuresHold(_ words: [String]) -> Bool {
        // Not the 5 of "5 Spice Noodles".
        let named = Set(Self.figures(Self.words(candidate.title)).map(\.value))
        var left = Self.figures(words).filter { !named.contains($0.value) }[...]
        let facts = candidate.facts.map { Self.figures(Self.words($0)) }.filter { !$0.isEmpty }
        while !left.isEmpty {
            guard let fact = facts.first(where: { left.starts(with: $0) }) else { return false }
            left = left.dropFirst(fact.count)
        }
        return true
    }

    private static func figures(_ words: [String]) -> [Figure] {
        words.enumerated().compactMap { index, word in
            let value = numbers[word] ?? word
            guard value.contains(where: \.isNumber) else { return nil }
            return Figure(value: value, unit: index + 1 < words.count ? words[index + 1] : "")
        }
    }

    /// Not "one", which is mostly "a quick one".
    private static let numbers = [
        "two": "2", "three": "3", "four": "4", "five": "5", "six": "6", "seven": "7", "eight": "8", "nine": "9", "ten": "10",
        "fifteen": "15", "twenty": "20", "thirty": "30", "forty": "40", "fifty": "50", "sixty": "60", "hundred": "100",
        "twice": "2x", "thrice": "3x", "couple": "2x", "dozen": "12", "once": "1x", "half": "0.5",
    ]

    // MARK: - Days and how often

    /// Words for when and how often, which have to be in the facts too.
    private static let times: Set<String> = {
        let days = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
        let months = ["january", "february", "march", "april", "june", "july", "august", "september", "october", "november", "december"]
        let others = [
            "today", "tonight", "tomorrow", "yesterday", "weekend", "weekday", "weeknight", "week", "month", "year",
            "minute", "hour", "always", "never", "every", "daily", "weekly", "monthly", "usually", "often", "frequently", "rarely", "recently", "lately", "last",
        ]
        return Set((days + months + others).flatMap { [$0, $0 + "s"] })
    }()

    private func daysHold(_ words: [String]) -> Bool {
        let told = Set(candidate.facts.flatMap(Self.words))
        return words.filter(Self.times.contains).allSatisfy {
            told.contains($0) || told.contains($0 + "s") || ($0.hasSuffix("s") && told.contains(String($0.dropLast())))
        }
    }

    // MARK: - The opposite

    private func historyHolds(_ words: [String]) -> Bool {
        // Once is no habit.
        var wrong: Set<String> = candidate.timesHad > 1
            ? []
            : ["usual", "regular", "regulars", "routine", "favourite", "favorite", "favourites", "favorites", "again", "staple", "familiar"]
        if !candidate.isNew { wrong.formUnion(["new", "untried", "first"]) }
        if !candidate.facts.contains(where: { $0.hasPrefix("No") }) { wrong.formUnion(["haven't", "hasn't", "wasn't"]) }
        // How long something takes isn't known, nor what's in it, which someone
        // may go by. Asked for something quick, the model called lasagne that,
        // so having asked doesn't make it so.
        wrong.formUnion(Self.claims.subtracting(Self.words(candidate.title) + Self.words(candidate.category)))
        return wrong.isDisjoint(with: words)
    }

    private static let claims: Set<String> = [
        "quick", "quicker", "quickly", "quickest", "fast", "faster", "speedy", "instant",
        "vegan", "vegetarian", "meatless", "gluten", "dairy", "nut", "nuts", "allergen", "halal", "kosher", "keto",
        "healthy", "healthier", "nutritious", "protein", "calorie", "calories",
    ]

    // MARK: - Names

    private func namesHold(_ reason: String, _ words: [String]) -> Bool {
        let own = Set(Self.words(candidate.title) + Self.words(candidate.category) + candidate.facts.flatMap(Self.words))
        guard people.flatMap(Self.words).allSatisfy({ !words.contains($0) || own.contains($0) }) else { return false }
        // Another meal by name is usually a fact about that one.
        let text = " " + words.joined(separator: " ") + " "
        let others = dishes.filter { !$0.repeats(candidate.dish) }.map(\.main)
        guard others.allSatisfy({ !text.contains(" " + Self.words($0).joined(separator: " ") + " ") }) else { return false }
        // A capital in the middle of a sentence is a name somebody made up.
        let tokens = reason.split { $0.isWhitespace || "-–—/".contains($0) }
        return zip(tokens, tokens.dropFirst()).allSatisfy { before, token in
            guard token.first(where: \.isLetter)?.isUppercase == true, !".!?".contains(before.last ?? " ") else { return true }
            return Self.words(String(token)).allSatisfy { own.contains($0) || Self.times.contains($0) || $0 == "i" }
        }
    }

    /// Folded, without what's around them.
    static func words(_ text: String) -> [String] {
        MealText.folded(text.replacingOccurrences(of: "’", with: "'"))
            .split { !($0.isLetter || $0.isNumber || $0 == "'") }
            .map(String.init)
    }
}
