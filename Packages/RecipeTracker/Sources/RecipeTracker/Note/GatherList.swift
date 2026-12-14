import Foundation

/// What to take out before cooking: the checklist cooking mode opens on.
///
/// Read from the note each time, like everything else about a recipe, and never
/// stored. It's a guess, and this is the only screen that goes by it: the
/// recipe itself still shows every line.
public struct GatherList: Equatable, Sendable {
    public struct Item: Identifiable, Equatable, Sendable {
        /// What its tick is kept under: its part, its line and its words, so it
        /// stays ticked when some other line is edited.
        public let id: String
        /// The words on screen: a stretch of the line exactly as typed.
        public let text: String
        /// The whole line it's in. Nil for one the person added themselves.
        public let line: String?
        /// The key of its part's heading, "" when it has none.
        public let part: String

        public var isAdded: Bool { line == nil }

        /// Its words with the amounts marked, for the bold. A time in it is
        /// nothing to tap here.
        public var segments: [RecipeSegment] {
            RecipeMarkScanner.segments(of: text, marks: RecipeMarkScanner.marks(in: text).filter { $0.kind == .amount })
        }
    }

    public struct Group: Identifiable, Equatable, Sendable {
        /// The note's own group, or -1 for what the person added.
        public let id: Int
        /// "Pan", as typed. Nil for lines with no heading.
        public let title: String?
        public let place: RecipePlace?
        public let items: [Item]

        public var isAdded: Bool { id == Self.added }
        static let added = -1
    }

    public let groups: [Group]
    /// What the person said isn't something to take out, and is in the note
    /// still: there to be put back.
    public let leftOut: [Item]

    public var items: [Item] { groups.flatMap(\.items) }
    public var isEmpty: Bool { groups.isEmpty }
    /// Whether there's a page to go back to: with everything on it left out
    /// there still is, or nothing could be put back.
    public var hasPage: Bool { !groups.isEmpty || !leftOut.isEmpty }

    /// How many of them are ticked. What was ticked can have gone since: left
    /// out, or its line reworded.
    public func count(tickedIn ids: Set<String>) -> Int { items.count { ids.contains($0.id) } }

    public init(_ note: RecipeNote, corrections: RecipeCorrections = RecipeCorrections()) {
        let headings = Set(note.groups.compactMap { $0.heading?.key })
        var used: [String: Int] = [:]
        func item(_ text: String, line: String?, part: String) -> Item {
            let key = [part, RecipeHeading.key(line ?? ""), RecipeHeading.key(text)].joined(separator: "\n")
            let count = used[key, default: 0]
            used[key] = count + 1
            return Item(id: count == 0 ? key : "\(key)\n\(count)", text: text, line: line, part: part)
        }

        var groups: [Group] = []
        var leftOut: [Item] = []
        for (group, found) in zip(note.groups, GatherFinder.find(in: note)) {
            var items: [Item] = []
            for thing in found {
                let item = item(thing.text, line: thing.line, part: group.heading?.key ?? "")
                if corrections.leavesOut(item, headings: headings) { leftOut.append(item) } else { items.append(item) }
            }
            if !items.isEmpty { groups.append(Group(id: group.id, title: group.title, place: group.place, items: items)) }
        }
        if !corrections.added.isEmpty {
            groups.append(Group(id: Group.added, title: nil, place: nil, items: corrections.added.map { item($0, line: nil, part: "") }))
        }
        self.groups = groups
        self.leftOut = leftOut
    }
}

/// Goes through a note's parts in order, keeping out what's on the list already
/// and what the recipe itself makes.
struct GatherFinder {
    struct Thing: Equatable {
        let text: String
        let line: String
    }

    /// One array for each of the note's groups.
    static func find(in note: RecipeNote) -> [[Thing]] {
        var finder = Self()
        return note.groups.map { finder.things(in: $0) }
    }

    /// Everything out so far, in any part.
    private var out = GatherNameIndex()
    /// Cut, washed or browned in a line above. "Put the leeks in" after "Wash
    /// the leeks" isn't another lot of leeks, in whichever part it's said.
    private var prepared = GatherNameIndex()
    /// What the parts above are headed.
    private var headings: [[String]] = []
    /// The part above had its Ingredients, so lines after it with no heading are
    /// its method, which nobody labelled.
    private var followsIngredients = false

    private mutating func things(in group: RecipeGroup) -> [Thing] {
        let hasIngredients = group.blocks.contains { $0.isIngredients && !$0.lines.isEmpty }
        followsIngredients = hasIngredients || (followsIngredients && group.heading == nil)
        let isUnlabelledMethod = followsIngredients && !hasIngredients
        var things: [Thing] = []
        var here = GatherNameIndex()

        func take(_ range: Range<String.Index>, of text: String, name: GatherName) {
            things.append(Thing(text: String(text[range]), line: text))
            here.insert(name)
            out.insert(name)
        }

        if let heading = thingRinsed(in: group) {
            take(heading.startIndex..<heading.endIndex, of: heading, name: GatherName(heading: heading))
        }
        for block in group.blocks {
            if block.isIngredients {
                for piece in block.lines.compactMap({ line in GatherReader.whole(line).map { (line, $0) } }) where !isMade(piece.1) {
                    take(piece.1.range, of: piece.0.text, name: piece.1.name)
                }
                continue
            }
            if hasIngredients, block.isMethod { continue }
            for line in block.lines {
                for piece in GatherReader.pieces(of: line) {
                    if isUnlabelledMethod, piece.source != .named { continue }
                    defer { if piece.source == .prepared || piece.isCutAlready { prepared.insert(piece.name) } }
                    guard !isMade(piece), !piece.name.isCovered(by: here) else { continue }
                    if piece.source != .named, !piece.hasAmount, piece.name.isCovered(by: prepared) { continue }
                    take(piece.range, of: line.text, name: piece.name)
                }
            }
        }
        if let heading = group.heading, !RecipeJoins.isFinal(heading.title) {
            let name = GatherName(heading: heading.title).whole
            if !name.isEmpty { headings.append(name) }
        }
        return things
    }

    /// "Chickpeas" over "Rinse", "peel": nothing under it says what's being
    /// rinsed, because the heading already has.
    private func thingRinsed(in group: RecipeGroup) -> String? {
        guard let heading = group.heading, group.place == nil || group.inheritsPlace, !RecipeJoins.isFinal(heading.title),
              let first = group.shownLines.first, GatherReader.isBareRawPreparation(first),
              !GatherName(heading: heading.title).isEmpty, heading.raw.contains(heading.title) else { return nil }
        return heading.title
    }

    /// Made further up in the same recipe: what an earlier part is headed, or
    /// "fried leeks" with the leeks already out.
    private func isMade(_ piece: GatherReader.Piece) -> Bool {
        if headings.contains(where: { piece.name.isMade(under: $0) }) { return true }
        guard let first = piece.name.whole.first, piece.name.whole.count > 1, GatherWords.cooked.contains(first) else { return false }
        return piece.name.isCovered(by: out)
    }
}

private extension GatherReader.Piece {
    /// "Sliced leeks": named, and cut up by the time anything else is said.
    var isCutAlready: Bool {
        guard source == .named, let first = name.whole.first else { return false }
        return GatherWords.cut.contains(first) || GatherWords.cooked.contains(first)
    }
}

private extension RecipeBlock {
    var isIngredients: Bool { subheading?.title.lowercased() == "ingredients" }
    var isMethod: Bool { subheading.map { RecipeTokenizer.isMethod($0.title) } ?? false }
}
