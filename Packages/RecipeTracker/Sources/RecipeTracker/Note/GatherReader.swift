import Foundation

/// Reads the things to take out of one line: "Add half cup cream and the rice"
/// gives "half cup cream and the rice", "Lid on, leave for 6 mins" gives
/// nothing. What it gives is always a range of the line, never words of its own.
///
/// A guess, made one line at a time, and only for the checklist cooking starts
/// on. Where it isn't sure it gives the line: one thing too many costs a
/// glance, one missing costs a trip to the shop.
enum GatherReader {
    struct Piece: Equatable {
        enum Source: Equatable {
            /// The line names it: "leeks + celery".
            case named
            /// "Add leeks": it goes in.
            case added
            /// "Chop the leeks": it's out already when it's added later.
            case prepared
        }

        let range: Range<String.Index>
        let source: Source
        /// What it is, with no amount and nothing about how it's cut, for
        /// telling a repeat.
        let name: GatherName
        /// The line gives it an amount of its own.
        let hasAmount: Bool
    }

    static func pieces(of line: RecipeLine) -> [Piece] {
        guard line.link == nil, !line.text.isEmpty else { return [] }
        return pieces(in: line.text, marks: line.marks)
    }

    static func pieces(in text: String, marks: [RecipeMark]) -> [Piece] {
        let reading = Reading(tokens: GatherToken.tokens(of: text, marks: marks))
        return reading.pieces(0..<reading.tokens.count, depth: 0)
    }

    /// A line under "Ingredients": all of it, whatever it says.
    static func whole(_ line: RecipeLine) -> Piece? {
        guard line.link == nil, !line.text.isEmpty else { return nil }
        let tokens = GatherToken.tokens(of: line.text, marks: line.marks)
        return Piece(
            range: line.text.startIndex..<line.text.endIndex, source: .named,
            name: GatherName(tokens, depth: 0), hasAmount: tokens.contains(where: \.isAmount)
        )
    }

    /// Whether a line is only "Rinse" or "wash and drain": about whatever its
    /// part is headed.
    static func isBareRawPreparation(_ line: RecipeLine) -> Bool {
        let words = GatherToken.tokens(of: line.text, marks: line.marks).filter { $0.isWord && !$0.isTime }
        guard let first = words.first, GatherWords.raw.contains(first.text) else { return false }
        return words.allSatisfy {
            GatherWords.raw.contains($0.text) || GatherWords.connectors.contains($0.text) || GatherWords.nothingToTake.contains($0.text)
        }
    }
}

// MARK: - What a thing is called

/// The words that say what something is, folded so "5 Tomatoes" and "tomato"
/// are one: kept whole, for a part's heading, and in pieces, for "beans and
/// rice".
struct GatherName: Equatable {
    let whole: [String]
    let parts: [[String]]
    /// "The rice", "more rice": said of something already there.
    var reference = Reference.none

    enum Reference { case none, the, again }

    var isEmpty: Bool { whole.isEmpty }

    /// Where a name is over: "butter for the tin" is butter.
    private static let closing: Set<String> = ["for", "to", "as", "without", "until", "if", "from", "per"]
    private static let joining: Set<String> = ["and", "&", "+", ",", "/", "or", "with", "into", "in", "over", "on"]

    init(_ tokens: some Collection<GatherToken>, depth: Int) {
        var whole: [String] = []
        var parts: [[String]] = [[]]
        for token in tokens where token.depth == depth {
            if token.isDash, !whole.isEmpty { break }
            if Self.closing.contains(token.text), !whole.isEmpty { break }
            if Self.joining.contains(token.text) {
                parts.append([])
                continue
            }
            guard token.isWord, !token.isAmount, !token.isTime, token.place == nil || token.isVerbalPlace,
                  !GatherWords.filler.contains(token.text) else { continue }
            let word = GatherWords.normal(token.text)
            whole.append(word)
            parts[parts.count - 1].append(word)
        }
        self.whole = whole
        // "2 eggs, beaten" is eggs.
        self.parts = parts.filter { words in
            !words.isEmpty && (parts.count == 1 || !words.allSatisfy { GatherWords.cut.contains($0) || GatherWords.cooked.contains($0) })
        }
    }

    /// A part's heading: "For the green sauce" is green sauce.
    init(heading: String) {
        let tokens = GatherToken.tokens(of: heading, marks: RecipeMarkScanner.marks(in: heading))
        self.init(tokens.drop { ["for", "to", "make", "making", "the"].contains($0.text) }, depth: 0)
    }

    /// Whether every one of this one's things is among `others`.
    func isCovered(by others: GatherNameIndex) -> Bool {
        guard !isEmpty else { return false }
        return others.contains(whole, reference) || parts.allSatisfy { others.contains($0, reference) }
    }

    /// Whether it's what a part is headed: "Fried fishcakes", under "For
    /// fishcakes". A letter typed another way doesn't make it something else.
    func isMade(under heading: [String]) -> Bool {
        guard !heading.isEmpty, !whole.isEmpty else { return false }
        let plain = Self.plain(whole)
        if plain.count == heading.count, zip(plain, heading).allSatisfy(GatherWords.isNearly) { return true }
        return Self.isSame(plain, as: heading, reference)
    }

    static func plain(_ words: [String]) -> [String] {
        let left = words.filter { !GatherWords.cut.contains($0) && !GatherWords.cooked.contains($0) }
        return left.isEmpty ? words : left
    }

    /// Whether `words` is the thing already listed as `listed`: the same
    /// words, or its last ones with only how it looks left off.
    static func isSame(_ words: [String], as listed: [String], _ reference: Reference) -> Bool {
        if words == listed { return true }
        guard let last = words.last, listed.count > words.count, listed.suffix(words.count).elementsEqual(words) else { return false }
        if listed.dropLast(words.count).allSatisfy(GatherWords.describing.contains) { return true }
        switch reference {
        case .again: return true
        case .the: return !GatherWords.kinds.contains(last)
        case .none: return false
        }
    }
}

/// Names by their last word, so a long note is looked through once.
struct GatherNameIndex {
    private var names: [String: [[String]]] = [:]

    mutating func insert(_ name: GatherName) {
        for words in Set(name.parts + [name.whole]) {
            if let last = words.last { names[last, default: []].append(words) }
        }
    }

    func contains(_ words: [String], _ reference: GatherName.Reference) -> Bool {
        let plain = GatherName.plain(words)
        guard let last = plain.last else { return false }
        return names[last, default: []].contains {
            GatherName.isSame(words, as: $0, reference) || GatherName.isSame(plain, as: $0, reference)
                || GatherName.isSame(plain, as: GatherName.plain($0), reference)
        }
    }
}

// MARK: - Words of a line

/// A word, a number or a mark of a line.
struct GatherToken: Equatable {
    enum Kind { case word, number, mark }

    let kind: Kind
    /// In lower case and without accents.
    let text: String
    let range: Range<String.Index>
    /// How many brackets it's inside. A bracket itself counts as inside.
    let depth: Int
    /// A dash with room around it, "thyme - a little", and not "paste-3 cubes".
    var isDash = false
    var isAmount = false
    var isTime = false
    var isNight = false
    var place: RecipePlace?

    var isWord: Bool { kind == .word }

    /// "Bake", "grind": a place said as something to do, so not one in a name.
    var isVerbalPlace: Bool { place != nil && GatherWords.preparing.contains(text) }

    static func tokens(of text: String, marks: [RecipeMark]) -> [GatherToken] {
        var tokens: [GatherToken] = []
        var depth = 0
        var spaced = true
        var index = text.startIndex

        func run(while belongs: (Character) -> Bool) -> Range<String.Index> {
            let start = index
            while index < text.endIndex, belongs(text[index]) { index = text.index(after: index) }
            return start..<index
        }
        func append(_ kind: Kind, _ range: Range<String.Index>, depth: Int) {
            let folded = String(text[range]).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            tokens.append(GatherToken(kind: kind, text: folded, range: range, depth: depth))
        }

        while index < text.endIndex {
            let character = text[index]
            if character.isWhitespace {
                index = text.index(after: index)
                if let last = tokens.last, last.kind == .mark, "-–—".contains(last.text) { tokens[tokens.count - 1].isDash = true }
                spaced = true
                continue
            }
            if character.isLetter {
                append(.word, run { $0.isLetter || $0 == "'" || $0 == "’" }, depth: depth)
            } else if character.isNumber {
                append(.number, run { $0.isNumber || $0 == "/" || $0 == "." }, depth: depth)
            } else {
                let start = index
                index = text.index(after: index)
                if "([".contains(character) { depth += 1 }
                append(.mark, start..<index, depth: depth)
                if ")]".contains(character) { depth = max(depth - 1, 0) }
                if "-–—".contains(character), spaced { tokens[tokens.count - 1].isDash = true }
            }
            spaced = false
        }

        for mark in marks {
            for index in tokens.indices where mark.range.overlaps(tokens[index].range) {
                switch mark.kind {
                case .amount: tokens[index].isAmount = true
                case .time: tokens[index].isTime = true
                case .nightBefore:
                    tokens[index].isTime = true
                    tokens[index].isNight = true
                }
            }
        }
        for mention in RecipePlaceFinder.mentions(in: text) {
            guard let range = Range(mention.range, in: text) else { continue }
            for index in tokens.indices where range.overlaps(tokens[index].range) { tokens[index].place = mention.place }
        }
        return tokens
    }
}

// MARK: - Reading

private struct Reading {
    let tokens: [GatherToken]

    private typealias Words = GatherWords

    private enum Role {
        case adding, preparing, withFirst, withOnly, stopping
    }

    private func text(_ index: Int, _ end: Int) -> String? { index < end ? tokens[index].text : nil }

    // MARK: Clauses

    /// One thing said: "peel", "cut (small pieces)", "add the rice".
    private struct Clause {
        var range: Range<Int>
        /// What cut it off was something to do, and not the end of the line.
        var isFollowedByAction = false
    }

    func pieces(_ range: Range<Int>, depth: Int) -> [GatherReader.Piece] {
        clauses(range, depth: depth).flatMap { pieces($0, depth: depth) }
    }

    private func clauses(_ whole: Range<Int>, depth: Int) -> [Clause] {
        var clauses: [Clause] = []
        var start = whole.lowerBound
        var index = start
        let end = whole.upperBound

        func close(at index: Int, next: Int, byAction: Bool) {
            if start < index { clauses.append(Clause(range: start..<index, isFollowedByAction: byAction)) }
            start = next
        }

        while index < end {
            let token = tokens[index]
            guard token.depth == depth else {
                index += 1
                continue
            }
            if endsSentence(index, end) {
                close(at: index, next: index + 1, byAction: false)
            } else if token.text == "then", index > start {
                close(at: index, next: index + 1, byAction: true)
            } else if index > start, Words.alwaysAdding.contains(token.text), !["to", "not", "don't", "don’t"].contains(tokens[index - 1].text) {
                // "After frying add the rice", with nothing in between.
                close(at: index, next: index, byAction: true)
            } else if index > start, Words.connectors.contains(token.text) || token.isDash {
                var next = index + 1
                while next < end, Words.connectors.contains(tokens[next].text) || Words.leadIns.contains(tokens[next].text) { next += 1 }
                let isDoing = role(at: start, end) != nil
                if next < end, startsAction(next, end, afterAction: isDoing) {
                    close(at: index, next: next, byAction: true)
                    index = next
                    continue
                }
            }
            index += 1
        }
        close(at: end, next: end, byAction: false)
        return clauses
    }

    private func endsSentence(_ index: Int, _ end: Int) -> Bool {
        let token = tokens[index]
        if [";", "!", "?"].contains(token.text) { return true }
        guard token.text == ".", !token.isAmount, index > 0, index + 1 < end else { return false }
        return !Words.shortened.contains(tokens[index - 1].text)
    }

    /// Whether what follows an "and" or a comma is another thing to do.
    private func startsAction(_ index: Int, _ end: Int, afterAction: Bool) -> Bool {
        guard opening(index, end, isFirst: false) != nil else { return false }
        let word = tokens[index].text
        let next = text(index + 1, end)
        let isPointedAt = next.map { Words.determiners.contains($0) || Words.pronouns.contains($0) } ?? false
        if Words.adjectives.contains(word) || Words.nouns.contains(word) { return isPointedAt }
        guard Words.either.contains(word) else { return true }
        // "2 onions peel and cut (small pieces)".
        if index > 1, Words.preparing.contains(tokens[index - 2].text) { return true }
        guard index + 1 < end else { return afterAction }
        return isPointedAt || tokens[index + 1].kind == .number || tokens[index + 1].isTime
            || Words.ending.contains(next!) || ["for", "with", "in", "on", "into"].contains(next!)
            || (afterAction && !Words.connectors.contains(next!))
    }

    // MARK: Doing words

    /// What kind of doing `index` starts, if it is one.
    private func role(at index: Int, _ end: Int) -> Role? {
        guard index < end, tokens[index].isWord else { return nil }
        let word = tokens[index].text
        // "Zest of 1 lime", "Splash of stock": how much, not what to do.
        if text(index + 1, end) == "of" { return nil }
        if isTwoWords(index, end) { return .preparing }
        // "Roll in sesame", where "roll out" and "roll the dough" give nothing.
        if word == "roll", text(index + 1, end) == "in" { return .adding }
        if Words.stopping.contains(word) { return .stopping }
        if Words.withFirst.contains(word) { return .withFirst }
        if Words.withOnly.contains(word) { return .withOnly }
        if Words.adding.contains(word) { return .adding }
        if Words.preparing.contains(word) { return .preparing }
        return nil
    }

    private func isTwoWords(_ index: Int, _ end: Int) -> Bool {
        guard Words.firstOfTwo.contains(tokens[index].text) else { return false }
        let next = text(index + 1, end) == "-" ? index + 2 : index + 1
        return text(next, end).map(Words.secondOfTwo.contains) ?? false
    }

    /// `role`, with the words that are only sometimes doing words settled by
    /// what comes after.
    private func opening(_ index: Int, _ end: Int, isFirst: Bool) -> (role: Role, next: Int)? {
        guard index < end, tokens[index].isWord else { return nil }
        let word = tokens[index].text
        if let role = role(at: index, end) {
            if isTwoWords(index, end) { return (role, text(index + 1, end) == "-" ? index + 3 : index + 2) }
            let next = text(index + 1, end)
            let isPointedAt = next.map { Words.determiners.contains($0) || Words.pronouns.contains($0) } ?? false
            if Words.adjectives.contains(word), let next, !isPointedAt, tokens[index + 1].kind != .number,
               !Words.ending.contains(next), !Words.particles.contains(next), next != "for", !Words.connectors.contains(next) {
                // "Brown sugar", "warm water".
                return nil
            }
            if next == nil, isFirst, Words.nounsAlone.contains(word) { return nil }
            return (role, index + 1)
        }
        // "Flip the fish", in a word this doesn't know: whatever comes before
        // "the" is being done to it.
        guard let next = text(index + 1, end), !Words.filler.contains(word), !Words.thingsAsVerbs.contains(word), !tokens[index].isAmount,
              !Words.prepositions.contains(word), !Words.whenWords.contains(word), !Words.pronouns.contains(word),
              ["the", "your", "it", "them", "everything"].contains(next) else { return nil }
        return (.preparing, index + 1)
    }

    // MARK: One clause

    private func pieces(_ clause: Clause, depth: Int) -> [GatherReader.Piece] {
        var start = clause.range.lowerBound
        let end = clause.range.upperBound
        let isFirst = start == 0

        func skipLeadIns() {
            while start < end, tokens[start].kind == .mark && tokens[start].depth == depth && tokens[start].text != "("
                || Words.leadIns.contains(tokens[start].text) { start += 1 }
        }
        skipLeadIns()
        guard start < end else { return [] }

        // "When it's hot, butter": what comes after the comma.
        if Words.whenWords.contains(tokens[start].text) {
            guard let comma = (start..<end).first(where: { tokens[$0].text == "," && tokens[$0].depth == depth }) else { return [] }
            return pieces(Clause(range: comma + 1..<end, isFollowedByAction: clause.isFollowedByAction), depth: depth)
        }

        // "In a pan heat oil", "Saute mode (oil, leeks)", "5 minutes rest".
        var isSomewhere = false
        while start < end {
            if let after = somewhere(start, end) ?? onHeat(start, end) ?? placeAlone(start, end) {
                isSomewhere = true
                start = after
            } else if tokens[start].isTime {
                isSomewhere = true
                start += 1
            } else {
                break
            }
            skipLeadIns()
        }

        if let (role, next) = opening(start, end, isFirst: isFirst) {
            if let from = madeOf(start, end, depth: depth) { return object(of: .preparing, from..<end, depth: depth) }
            let found = object(of: role, next..<end, depth: depth)
            return found.isEmpty ? listed(start..<end, depth: depth, atLeast: role == .stopping || role == .withOnly ? 2 : 1) : found
        }
        guard start < end else { return [] }
        if isSomewhere, tokens[start].text == "(" { return listed(start..<end, depth: depth, atLeast: 1) }
        guard !Words.pronouns.contains(tokens[start].text) else { return [] }
        return named(start..<end, clause, depth: depth)
    }

    /// "Make a paste with garlic and oil", "keep 2 eggs ready": the few that stop
    /// at nothing to take out, and here name something all the same.
    private func madeOf(_ index: Int, _ end: Int, depth: Int) -> Int? {
        guard Words.making.contains(tokens[index].text), index + 1 < end, tokens[index + 1].text != "sure" else { return nil }
        if tokens[index + 1].kind == .number || tokens[index + 1].isAmount { return tokens[index + 1].isTime ? nil : index + 1 }
        return (index + 1..<end).first { ["with", "of", "from", "using"].contains(tokens[$0].text) && tokens[$0].depth == depth }.map { $0 + 1 }
    }

    /// "Leeks + celery", "butter in pan": the thing, without where it goes.
    private func named(_ range: Range<Int>, _ clause: Clause, depth: Int) -> [GatherReader.Piece] {
        let start = range.lowerBound
        var end = range.upperBound
        // "Potatoes should be soft": unless it starts with how much.
        if tokens[start].kind != .number, !tokens[start].isAmount,
           range.contains(where: { tokens[$0].depth == depth && Words.remarks.contains(tokens[$0].text) }) { return [] }
        let cut = cut(start + 1, end, depth: depth, isNamed: true)
        var rest: [GatherReader.Piece] = []
        if let cut { (end, rest) = carriedOn(cut, start, end, depth: depth) }
        if clause.isFollowedByAction, cut == nil, end - start > 1, tokens[end - 1].isWord,
           tokens[end - 1].place == nil, Words.preparing.contains(tokens[end - 1].text) {
            // "2 onions peel | and chop".
            end -= 1
        }
        // "Peel and cut (thin slices)": in brackets, how rather than what.
        return piece(start, end, depth: depth, .named, refusing: depth > 0 ? Words.shapes : [], trimming: Words.connectors) + rest
    }

    /// What's put in, or cut up: what comes after the doing word.
    private func object(of role: Role, _ range: Range<Int>, depth: Int, isRest: Bool = false) -> [GatherReader.Piece] {
        guard role != .stopping else { return [] }
        var start = range.lowerBound
        let end = range.upperBound
        if role == .withFirst || role == .withOnly {
            if let with = range.first(where: { tokens[$0].text == "with" && tokens[$0].depth == depth }) {
                start = with + 1
            } else if role == .withOnly {
                return []
            }
        }

        var reference = GatherName.Reference.none
        while start < end {
            let token = tokens[start]
            if let after = somewhere(start, end) ?? onHeat(start, end) ?? placeAlone(start, end) {
                start = after
            } else if Words.pronouns.contains(token.text), text(start + 1, end) == "with" {
                // "Mix everything with yoghurt".
                start += 2
            } else if Words.determiners.contains(token.text) {
                if reference == .none { reference = .the }
                start += 1
            } else if token.isTime || (token.kind == .mark && token.text != "(") || Words.connectors.contains(token.text)
                        || (Words.particles.contains(token.text) && intoShape(start, end) == nil)
                        || (start > range.lowerBound && Words.connectors.contains(tokens[start - 1].text) && isTail(start, end)) || (isRest && token.text == "of") {
                start += 1
            } else {
                break
            }
        }
        guard start < end, tokens[start].text != "(", !Words.ending.contains(tokens[start].text),
              !["to", "for"].contains(tokens[start].text), intoShape(start, end) == nil else { return [] }
        // "Simmer 10 mins, stirring often".
        if isRest || tokens[range.lowerBound..<start].contains(where: { $0.isTime || $0.text == "," }),
           tokens[start].text.hasSuffix("ing"), !Words.thingsInIng.contains(tokens[start].text) { return [] }

        var stop = end
        var rest: [GatherReader.Piece] = []
        if let cut = cut(start + 1, end, depth: depth, isNamed: false) { (stop, rest) = carriedOn(cut, start, end, depth: depth) }
        return piece(
            start, stop, depth: depth, role == .preparing ? .prepared : .added, refusing: role == .preparing ? Words.shapes : [],
            trimming: Words.connectors.union(Words.particles).union(Words.states), reference: reference
        ) + rest
    }

    /// The last doing word of "peel and toast", which has nothing after it.
    private func isTail(_ index: Int, _ end: Int) -> Bool {
        guard Words.preparing.contains(tokens[index].text) else { return false }
        return index + 1 >= end || tokens[index + 1].isTime || Words.determiners.contains(tokens[index + 1].text)
    }

    /// "(oil, leeks, paste-3 cubes)", after a cooking word: each of them.
    private func listed(_ range: Range<Int>, depth: Int, atLeast count: Int) -> [GatherReader.Piece] {
        guard let open = range.first(where: { tokens[$0].text == "(" && tokens[$0].depth == depth + 1 }) else { return [] }
        let close = (open + 1..<range.upperBound).first { tokens[$0].text == ")" && tokens[$0].depth == depth + 1 } ?? range.upperBound
        var found: [GatherReader.Piece] = []
        var start = open + 1
        for index in open + 1...close {
            guard index == close || (tokens[index].depth == depth + 1 && [",", ";"].contains(tokens[index].text)) else { continue }
            if start < index { found += pieces(start..<index, depth: depth + 1) }
            start = index + 1
        }
        return found.count >= count ? found : []
    }

    // MARK: Where a thing stops

    private struct Cut {
        let index: Int
        /// The end of what cut it, when more can follow: "leeks | to pan |
        /// with 1 cup stock". Nil after "until" and its like.
        let after: Int?
    }

    /// - Parameter isNamed: the line names it, and so says how it's wanted too:
    ///   "beans soaked overnight", "bread cut into cubes".
    private func cut(_ from: Int, _ end: Int, depth: Int, isNamed: Bool) -> Cut? {
        guard from < end else { return nil }
        for index in from..<end where tokens[index].depth == depth {
            let token = tokens[index]
            if Words.ending.contains(token.text) { return Cut(index: index, after: nil) }
            if let after = somewhere(index, end) ?? onHeat(index, end) ?? (isNamed ? nil : intoShape(index, end)) {
                return Cut(index: index, after: after)
            }
            let time = token.text == "for" ? index + 1 : index
            if time < end, tokens[time].isTime, !(isNamed && tokens[time].isNight) {
                return Cut(index: index, after: (time..<end).first { !tokens[$0].isTime } ?? end)
            }
            // "Wash - chop", "mash - saute mode", but not "thyme - very little".
            if token.isDash, index + 1 < end, opening(index + 1, end, isFirst: false) != nil || tokens[index + 1].isTime
                || placeAlone(index + 1, end) != nil || somewhere(index + 1, end) != nil {
                return Cut(index: index, after: nil)
            }
        }
        return nil
    }

    /// Where a thing that was cut short ends, and what came after the cut.
    ///
    /// When that's only its amount the thing runs on to it: "beans over night
    /// (2/3 cup)" is one stretch of the line, with the amount inside.
    private func carriedOn(_ cut: Cut, _ start: Int, _ end: Int, depth: Int) -> (stop: Int, rest: [GatherReader.Piece]) {
        guard let after = cut.after, after < end else { return (cut.index, []) }
        let rest = tokens[after..<end]
        let isOnlyAnAmount = rest.contains(where: \.isAmount) && rest.allSatisfy {
            $0.isAmount || $0.kind == .mark || Words.filler.contains($0.text)
        }
        if isOnlyAnAmount, !tokens[start..<cut.index].contains(where: \.isAmount) { return (end, []) }
        return (cut.index, object(of: .adding, after..<end, depth: depth, isRest: true))
    }

    /// "Into the pan", "in fridge": the index after it.
    private func somewhere(_ index: Int, _ end: Int) -> Int? {
        guard index < end, Words.prepositions.contains(tokens[index].text) else { return nil }
        var next = index + 1
        if tokens[index].text == "out", text(next, end) == "of" { next += 1 }
        while next < end, next - index <= 4, Words.placeArticles.contains(tokens[next].text) { next += 1 }
        guard next < end, tokens[next].isWord else { return nil }
        if Words.coolers.contains(tokens[next].text) { return next + 1 }
        guard tokens[next].place != nil, !Words.preparing.contains(tokens[next].text) || tokens[next].text == "microwave" else { return nil }
        while next < end, tokens[next].place != nil { next += 1 }
        return next
    }

    /// "Saute mode", "Pan -", "pressure cook": a place on its own at the start.
    /// "Pan fried noodles" is something to take out.
    private func placeAlone(_ index: Int, _ end: Int) -> Int? {
        guard index < end, tokens[index].place != nil, role(at: index, end) == nil else { return nil }
        var next = index
        while next < end, tokens[next].place != nil { next += 1 }
        return next == end || tokens[next].kind == .mark || tokens[next].isTime ? next : nil
    }

    /// "On low heat", "over a medium flame".
    private func onHeat(_ index: Int, _ end: Int) -> Int? {
        guard index < end, ["on", "over", "at", "to"].contains(tokens[index].text) else { return nil }
        var next = index + 1
        while next < end, ["a", "the", "very"].contains(tokens[next].text) { next += 1 }
        guard next < end, Words.heat.contains(tokens[next].text) else { return nil }
        while next < end, Words.heat.contains(tokens[next].text) || ["to", "-"].contains(tokens[next].text) { next += 1 }
        return next
    }

    /// "Into small pieces".
    private func intoShape(_ index: Int, _ end: Int) -> Int? {
        guard index < end, ["into", "in"].contains(tokens[index].text) else { return nil }
        var next = index + 1
        while next < end, tokens[next].kind == .number || tokens[next].isAmount || tokens[next].text == "-"
            || Words.howCut.contains(tokens[next].text) { next += 1 }
        guard next < end, Words.shapes.contains(tokens[next].text) else { return nil }
        // "Mix in paste" puts paste in; "grind into paste" makes it.
        if tokens[index].text == "in", Words.madeUp.contains(tokens[next].text) { return nil }
        return next + 1
    }

    // MARK: A thing

    private func piece(
        _ start: Int,
        _ stop: Int,
        depth: Int,
        _ source: GatherReader.Piece.Source,
        refusing refused: Set<String>,
        trimming: Set<String>,
        reference: GatherName.Reference = .none
    ) -> [GatherReader.Piece] {
        var end = stop
        while end > start {
            let last = tokens[end - 1]
            let isLoose = last.kind == .mark && ![")", "]", "%"].contains(last.text) && !last.isAmount
            guard isLoose || (last.depth == depth && !last.isAmount && trimming.contains(last.text)) else { break }
            end -= 1
        }
        guard start < end else { return [] }
        let found = tokens[start..<end]
        let saysSomething = found.contains {
            $0.depth == depth && $0.isWord && !$0.isAmount && !$0.isTime && ($0.place == nil || $0.isVerbalPlace)
                && !Words.nothingToTake.contains($0.text) && !refused.contains($0.text)
                && !Words.cut.contains($0.text) && !Words.cooked.contains($0.text)
        }
        guard saysSomething else { return [] }
        var name = GatherName(found, depth: depth)
        let opening = found.prefix { $0.isAmount || $0.kind == .number || Words.filler.contains($0.text) }
        name.reference = opening.contains { Words.again.contains($0.text) } ? .again : reference
        return [GatherReader.Piece(
            range: tokens[start].range.lowerBound..<tokens[end - 1].range.upperBound,
            source: source, name: name, hasAmount: found.contains(where: \.isAmount)
        )]
    }
}
