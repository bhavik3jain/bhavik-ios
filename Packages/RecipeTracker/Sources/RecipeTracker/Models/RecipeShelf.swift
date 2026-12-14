import Foundation

/// The chips over the list.
enum RecipeFilter: String, CaseIterable, Identifiable, Sendable {
    case all, nightBefore, twoWays

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "All"
        case .nightBefore: "Night before"
        case .twoWays: "Two ways"
        }
    }

    func includes(_ outline: RecipeOutline) -> Bool {
        switch self {
        case .all: true
        case .nightBefore: outline.startsNightBefore
        case .twoWays: outline.wayCount >= 2
        }
    }
}

/// One recipe as the list needs it.
struct RecipeListEntry: Identifiable, Equatable, Sendable {
    /// The recipe's object ID as a string.
    let id: String
    let name: String
    /// Every way's note, for search.
    let text: String
    let outline: RecipeOutline

    func matches(_ words: [String]) -> Bool {
        words.allSatisfy { name.localizedStandardContains($0) || text.localizedStandardContains($0) }
    }
}

/// What the list shows: the chips with their counts, the recipes written
/// down, and the ones that are only a name or a link.
struct RecipeShelf: Equatable, Sendable {
    struct Chip: Identifiable, Equatable, Sendable {
        let filter: RecipeFilter
        let count: Int
        var id: String { filter.id }
    }

    /// Empty when only All is left: a single chip filters nothing.
    let chips: [Chip]
    /// The filter in use. A chip that has gone — its last recipe was
    /// changed while it was picked — falls back to All instead of an empty list
    /// with nothing on screen to say why.
    let filter: RecipeFilter
    let written: [RecipeListEntry]
    let unwritten: [RecipeListEntry]

    var isEmpty: Bool { written.isEmpty && unwritten.isEmpty }

    init(_ entries: [RecipeListEntry], filter wanted: RecipeFilter = .all, search: String = "") {
        let counted = RecipeFilter.allCases
            .map { filter in Chip(filter: filter, count: entries.count { filter.includes($0.outline) }) }
            .filter { $0.count > 0 }
        chips = counted.count > 1 ? counted : []
        let filter = chips.contains { $0.filter == wanted } ? wanted : .all
        self.filter = filter

        let words = search.split(whereSeparator: \.isWhitespace).map(String.init)
        let shown = entries
            .filter { filter.includes($0.outline) && $0.matches(words) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        written = shown.filter { !$0.outline.isUnwritten }
        unwritten = shown.filter(\.outline.isUnwritten)
    }
}

@MainActor
extension RecipeListEntry {
    init(_ recipe: SharedRecipe) {
        self.init(
            id: recipe.uri,
            name: recipe.displayName,
            text: recipe.orderedWays.map(\.note).joined(separator: "\n"),
            outline: recipe.outline
        )
    }
}
