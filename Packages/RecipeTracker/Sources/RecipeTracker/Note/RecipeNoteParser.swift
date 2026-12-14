import Foundation

/// Turns a note into groups of lines. Two passes over the lines: what each
/// one is (a bullet, a heading, plain text), then which group it falls in.
/// `RecipeStationPlan` draws what comes out.
enum RecipeNoteParser {
    static func parse(_ text: String, corrections: RecipeCorrections) -> RecipeNote {
        let tokens = RecipeTokenizer.tokens(of: text)
        var groups = grouped(tokens)
        moveFirstLines(in: &groups, to: corrections.firstLines)
        applyPlaces(to: &groups, corrections: corrections)
        RecipeJoins.resolve(&groups, corrections: corrections)
        return RecipeNote(groups: groups)
    }

    // MARK: - Grouping

    private struct Builder {
        var labels: [RecipeHeading] = []
        var heading: RecipeHeading?
        var blocks: [(subheading: RecipeHeading?, lines: [RecipeLine])] = []
        /// Indents of the bullets this line's level is counted from.
        var indents: [Int] = []

        var isBareHeading: Bool { heading != nil && blocks.isEmpty }
        var isUnderMethod: Bool { blocks.last?.subheading.map { RecipeTokenizer.isMethod($0.title) } ?? false }

        mutating func append(_ line: RecipeLine) {
            if blocks.isEmpty { blocks.append((nil, [])) }
            blocks[blocks.count - 1].lines.append(line)
        }

        mutating func startBlock(_ subheading: RecipeHeading) {
            blocks.append((subheading, []))
            indents = []
        }

        mutating func level(of token: RecipeToken, after previous: RecipeToken?) -> Int {
            guard token.marker != nil else {
                // A plain line set in under a bullet carries that bullet on;
                // any other starts again at the edge.
                if let previous, previous.marker != nil, !token.hasBlankAbove, token.width > previous.width {
                    return indents.count
                }
                indents = []
                return 0
            }
            while let last = indents.last, last > token.width { indents.removeLast() }
            if indents.last != token.width { indents.append(token.width) }
            return max(indents.count - 1, 0)
        }
    }

    private static func grouped(_ tokens: [RecipeToken]) -> [RecipeGroup] {
        var builders: [Builder] = []
        var current: Builder?
        /// The token before this one, headings included.
        var previous: RecipeToken?
        /// Set inside a "* In pan:" part: anything no deeper than its bullet is
        /// out of it again.
        var bulletHeadingWidth: Int?

        func close() {
            if let finished = current { builders.append(finished) }
            current = nil
        }

        for token in tokens {
            if let heading = token.heading {
                switch token.role {
                case .subheading:
                    if current == nil { current = Builder() }
                    current?.startBlock(heading)
                default:
                    var labels: [RecipeHeading] = []
                    if let above = current, above.isBareHeading {
                        labels = above.labels + [above.heading].compactMap { $0 }
                        current = nil
                    }
                    close()
                    current = Builder(labels: labels, heading: heading)
                    bulletHeadingWidth = token.marker == nil ? nil : token.width
                }
                previous = token
                continue
            }

            if current == nil {
                current = Builder()
            } else if startsOwnGroup(token, after: previous, in: current!, bulletHeadingWidth: bulletHeadingWidth) {
                close()
                current = Builder()
                bulletHeadingWidth = nil
            }
            let level = current!.level(of: token, after: previous)
            current!.append(token.line(level: level))
            previous = token
        }
        close()

        return builders.enumerated().map { index, builder in
            RecipeGroup(
                id: index,
                labels: builder.labels,
                heading: builder.heading,
                blocks: builder.blocks.enumerated().map { RecipeBlock(id: $0.offset, subheading: $0.element.subheading, lines: $0.element.lines) }
            )
        }
    }

    /// Whether a line that isn't a heading leaves the group it would fall in.
    private static func startsOwnGroup(
        _ token: RecipeToken,
        after previous: RecipeToken?,
        in group: Builder,
        bulletHeadingWidth: Int?
    ) -> Bool {
        // Back out to the level of "* In pan:": whatever this is, it isn't in the pan.
        if let bulletHeadingWidth, token.width <= bulletHeadingWidth { return true }
        guard token.marker == nil, let previous, previous.heading == nil else { return false }
        // Still to come is this part's own "Method": a gap in its ingredients
        // doesn't end it, or the method would hang off the stray lines.
        if token.isBeforeSubheading { return false }
        if previous.marker != nil {
            // "tip everything from bowl into pan", straight after a list. Set in
            // under the bullet it's that bullet's second line.
            return token.hasBlankAbove || token.width <= previous.width
        }
        return token.hasBlankAbove && !group.isUnderMethod
    }

    // MARK: - Corrections

    private static func moveFirstLines(in groups: inout [RecipeGroup], to key: String?) {
        guard let key, let first = groups.first, first.heading == nil, !first.isOnlyLinks,
              let target = groups.firstIndex(where: { $0.heading?.key == key })
        else { return }
        // First, because they were typed first.
        groups[target].blocks = first.blocks + groups[target].blocks
        groups.removeFirst()
        for index in groups.indices {
            groups[index].id = index
            groups[index].blocks = groups[index].blocks.enumerated().map {
                RecipeBlock(id: $0.offset, subheading: $0.element.subheading, lines: $0.element.lines)
            }
        }
    }

    private static func applyPlaces(to groups: inout [RecipeGroup], corrections: RecipeCorrections) {
        for index in groups.indices {
            guard let heading = groups[index].heading else { continue }
            switch corrections.place(forHeading: heading.key) {
            case .automatic: groups[index].place = RecipePlaceFinder.place(inHeading: heading.title)
            case .place(let place): groups[index].place = place
            case .none:
                groups[index].place = nil
                groups[index].refusesPlace = true
            }
        }
    }
}

// MARK: - Lines

/// One line of the note and what it is.
struct RecipeToken {
    enum Role {
        case line
        /// Starts a part.
        case part
        /// "Ingredients" or "Method": inside the part above it.
        case subheading
    }

    let index: Int
    let raw: String
    /// The indent's width, a tab counting to the next multiple of four.
    let width: Int
    let marker: String?
    let text: String
    let link: RecipeLink?
    let hasBlankAbove: Bool
    var role = Role.line
    var heading: RecipeHeading?
    /// The next heading after this line is an "Ingredients" or a "Method".
    var isBeforeSubheading = false

    func line(level: Int) -> RecipeLine {
        RecipeLine(
            id: index,
            raw: raw,
            marker: marker,
            text: text,
            level: level,
            marks: link == nil ? RecipeMarkScanner.marks(in: text) : [],
            link: link,
            transfer: link == nil ? RecipeTransferFinder.transfer(in: text) : nil,
            hasBlankAbove: hasBlankAbove
        )
    }
}

enum RecipeTokenizer {
    /// Every line with something on it, and which of them are headings.
    static func tokens(of text: String) -> [RecipeToken] {
        var tokens: [RecipeToken] = []
        var blank = false
        // `isNewline`, not "\n": Swift reads a Windows "\r\n" as one character
        // that equals neither half, and a note split on "\n" alone came out of
        // it as a single line.
        for (index, raw) in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).enumerated() {
            guard raw.contains(where: { !$0.isWhitespace }) else {
                blank = true
                continue
            }
            tokens.append(token(index: index, raw: String(raw), hasBlankAbove: blank))
            blank = false
        }
        findHeadings(in: &tokens)
        return tokens
    }

    private static func token(index: Int, raw: String, hasBlankAbove: Bool) -> RecipeToken {
        let indent = raw.prefix(while: \.isWhitespace)
        let width = indent.reduce(0) { $1 == "\t" ? ($0 / 4 + 1) * 4 : $0 + 1 }
        let rest = raw.dropFirst(indent.count)
        let marker = marker(of: rest)
        let text = rest.dropFirst(marker?.count ?? 0).trimmingWhitespace
        return RecipeToken(
            index: index,
            raw: raw,
            width: width,
            marker: marker,
            text: text,
            link: link(in: text),
            hasBlankAbove: hasBlankAbove
        )
    }

    // MARK: Markers

    private static let dots: Set<Character> = ["•", "◦", "▪", "‣", "●", "○", "∙"]

    /// "*", "-", "•", "1.)", "1.", "1)", "- [ ]": the marker as typed, or nil.
    static func marker(of rest: Substring) -> String? {
        guard let first = rest.first else { return nil }
        let after = rest.dropFirst()
        if dots.contains(first) { return String(first) }
        if first == "*" || first == "-" || first == "–" || first == "—" {
            if isBold(String(rest)) { return nil }
            let standsAlone = after.first?.isWhitespace ?? true
            // "*Oil" is a bullet typed in a hurry; "*maybe*" is emphasis.
            guard standsAlone || (first == "*" && after.first != "*" && !after.contains("*")) else { return nil }
            if first == "-" || first == "*" {
                for box in [" [ ]", " [x]", " [X]"] where after.hasPrefix(box) { return String(first) + box }
            }
            return String(first)
        }
        let digits = rest.prefix { $0.isASCII && $0.isNumber }
        guard !digits.isEmpty, digits.count <= 3 else { return nil }
        let end = rest.dropFirst(digits.count)
        if end.hasPrefix(".)") { return digits + ".)" }
        if end.hasPrefix(")") { return digits + ")" }
        // "1.5 cups" is a quantity, not the first step.
        if end.hasPrefix("."), end.dropFirst().first?.isWhitespace ?? true { return digits + "." }
        return nil
    }

    // MARK: Links

    private static let addressExpression = NSRegularExpression.recipe(#"(?:https?://|www\.)[^\s<>"]+$"#)

    /// A line that is a web address, or ends in one after a short title.
    static func link(in text: String) -> RecipeLink? {
        guard let match = addressExpression.firstMatch(in: text, range: text.recipeNSRange),
              let range = Range(match.range, in: text) else { return nil }
        let address = String(text[range])
        let full = address.lowercased().hasPrefix("www.") ? "https://" + address : address
        guard let url = URL(string: full), let host = url.host(), host.contains(".") else { return nil }
        let before = text[..<range.lowerBound].trimmingWhitespace
        guard !before.isEmpty else { return RecipeLink(address: address, url: url, title: nil) }
        // "Title: address". A sentence that happens to end in one stays a line.
        guard before.count <= 80 else { return nil }
        let title = (before.hasSuffix(":") || before.hasSuffix("-") || before.hasSuffix("–")
            ? before.dropLast() : Substring(before)).trimmingWhitespace
        return RecipeLink(address: address, url: url, title: title.isEmpty ? nil : title)
    }

    // MARK: Headings

    /// "**Sauce**", "**Sauce:**" or "**Sauce**:", and nothing else on the line.
    static func isBold(_ text: String) -> Bool {
        var inner = text.trimmingWhitespace
        if inner.hasSuffix(":") { inner.removeLast() }
        guard inner.count > 4, inner.hasPrefix("**"), inner.hasSuffix("**") else { return false }
        let words = inner.dropFirst(2).dropLast(2)
        return !words.contains("**") && words.contains { !$0.isWhitespace }
    }

    /// The heading without its colon and asterisks, which are only hidden: the
    /// line keeps them.
    static func title(of text: String) -> String {
        var title = text.trimmingWhitespace
        func dropColon() {
            if title.hasSuffix(":") { title = title.dropLast().trimmingWhitespace }
        }
        dropColon()
        if title.count > 4, title.hasPrefix("**"), title.hasSuffix("**") {
            title = title.dropFirst(2).dropLast(2).trimmingWhitespace
            dropColon()
        }
        return title
    }

    private static func isSubheading(_ title: String) -> Bool {
        title.lowercased() == "ingredients" || isMethod(title)
    }

    static func isMethod(_ title: String) -> Bool {
        ["method", "methods"].contains(title.lowercased())
    }

    private static func findHeadings(in tokens: inout [RecipeToken]) {
        markSureHeadings(in: &tokens)
        markShortHeadings(in: &tokens)
        var subheadingAhead = false
        for index in tokens.indices.reversed() {
            tokens[index].isBeforeSubheading = subheadingAhead
            if tokens[index].heading != nil { subheadingAhead = tokens[index].role == .subheading }
        }
    }

    /// The ones that say so themselves: a colon, whole-line bold, the words
    /// Ingredients and Method, a bullet ending in a colon with deeper bullets.
    private static func markSureHeadings(in tokens: inout [RecipeToken]) {
        for index in tokens.indices {
            let token = tokens[index]
            guard token.link == nil else { continue }
            let title = title(of: token.text)
            guard title.contains(where: { $0.isLetter || $0.isNumber }) else { continue }
            let hasColon = token.text.hasSuffix(":") || token.text.hasSuffix(":**")

            if token.marker != nil {
                guard hasColon, index + 1 < tokens.count else { continue }
                let next = tokens[index + 1]
                guard next.marker != nil, next.width > token.width else { continue }
            } else {
                guard hasColon || isBold(token.text) || isSubheading(title) else { continue }
            }
            tokens[index].role = isSubheading(title) ? .subheading : .part
            tokens[index].heading = RecipeHeading(id: token.index, raw: token.raw, title: title)
        }
    }

    /// The ones only their position gives away: a short line on its own at the
    /// start or after a blank line, with a list or another heading straight
    /// under it ("Beans", "For the salad", "Assembly").
    private static func markShortHeadings(in tokens: inout [RecipeToken]) {
        // Which could be one, from the bottom up, since "Assembly" depends on
        // "For tacos" under it. The number is how many stand on each other.
        var depth = [Int](repeating: 0, count: tokens.count)
        for index in tokens.indices.reversed() where tokens[index].heading == nil {
            guard isShort(tokens[index]), index + 1 < tokens.count, !tokens[index + 1].hasBlankAbove else { continue }
            let next = tokens[index + 1]
            if next.role == .subheading || (next.heading == nil && next.marker != nil) {
                depth[index] = 1
            } else if next.heading != nil || depth[index + 1] == 1 {
                // Over another heading it has to read like one itself: "oil in
                // pan" above "in a bowl:" is the first thing to do, not a title.
                depth[index] = readsAsTitle(tokens[index].text) ? 2 : 0
            }
        }
        for index in tokens.indices where depth[index] > 0 {
            let token = tokens[index]
            let opens = index == 0 || token.hasBlankAbove
            // "Assembly" then "For tacos" then the list, or "Assembly:" typed
            // with its colon over a part that has Ingredients of its own.
            let underLabel = index > 0 && tokens[index - 1].heading != nil
                && (depth[index - 1] == 2 || (tokens[index - 1].role == .part && tokens[index + 1].role == .subheading))
            guard opens || underLabel || isOnlyAPlace(token.text) else { continue }
            tokens[index].role = .part
            tokens[index].heading = RecipeHeading(id: token.index, raw: token.raw, title: title(of: token.text))
        }
    }

    private static func isShort(_ token: RecipeToken) -> Bool {
        guard token.marker == nil, token.link == nil, token.text.count <= 45,
              token.text.split(whereSeparator: \.isWhitespace).count <= 7,
              token.text.contains(where: \.isLetter),
              let last = token.text.last, !".,;!?".contains(last)
        else { return false }
        // "2 cups rice" or "boil for 5 mins" is something to do or put in.
        return !RecipeMarkScanner.marks(in: token.text).contains { mark in
            mark.time != nil || (mark.kind == .amount && mark.range.lowerBound == token.text.startIndex)
        }
    }

    private static func readsAsTitle(_ text: String) -> Bool {
        guard let first = text.first, !first.isLowercase,
              text.split(whereSeparator: \.isWhitespace).count <= 4 else { return false }
        return RecipePlaceFinder.mentions(in: text).isEmpty || isOnlyAPlace(text)
    }

    private static let placeOnly = NSRegularExpression.recipe(#"^(?:(?:for|in|on|into|the|a|an|your)\s+)*$"#)

    /// "Pan", "In a bowl", "On the stove", "Final": a heading wherever it
    /// stands, with a list under it.
    private static func isOnlyAPlace(_ text: String) -> Bool {
        if RecipeJoins.isFinal(text) { return true }
        let mentions = RecipePlaceFinder.mentions(in: text)
        guard mentions.count == 1, NSMaxRange(mentions[0].range) == text.utf16.count else { return false }
        let before = (text as NSString).substring(to: mentions[0].range.location)
        return placeOnly.firstMatch(in: before, range: before.recipeNSRange) != nil
    }
}

extension StringProtocol {
    var trimmingWhitespace: String { trimmingCharacters(in: .whitespaces) }
}
