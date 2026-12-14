import Foundation

/// The little picture beside a recipe's name.
public enum RecipeIcon: Equatable, Hashable, Sendable {
    case place(RecipePlace)
    /// Nothing in it says where it's made.
    case list
    /// Only a name so far.
    case title
    /// Only a web address.
    case video
    case link
}

/// What the list, the peek and search need to know about a recipe, read from
/// the notes of all its ways.
///
/// With more than one way it speaks for the last: a dish written down again is
/// written down the way it's made now, and that's the one the recipe opens on.
public struct RecipeOutline: Equatable, Sendable {
    public let icon: RecipeIcon
    /// "Pan, Bowl, Final", or the first lines when there are no headings.
    public let detail: String
    public let wayCount: Int
    public let startsNightBefore: Bool
    /// A web address among the words. Not set when the address is all there is.
    public let hasLink: Bool
    /// Nothing to cook from yet: only a name, or only an address.
    public let isUnwritten: Bool

    /// Lines enough for one line of a list, however wide.
    static let firstLines = 5

    public init(notes: [RecipeNote]) {
        wayCount = notes.count
        startsNightBefore = notes.contains(where: \.startsNightBefore)
        guard let note = notes.last(where: \.hasText) else {
            let links = notes.flatMap(\.links)
            isUnwritten = true
            hasLink = false
            if let link = links.first {
                icon = link.isVideo ? .video : .link
                detail = "Only a link, \(link.host)"
            } else {
                icon = .title
                detail = "Only the title"
            }
            return
        }
        isUnwritten = false
        hasLink = notes.contains { !$0.links.isEmpty }
        icon = Self.place(of: note).map(RecipeIcon.place) ?? .list
        let titles = note.groups.compactMap(\.title)
        detail = titles.isEmpty
            ? note.lines.filter { $0.link == nil && !$0.text.isEmpty }.prefix(Self.firstLines).map(\.text).joined(separator: ", ")
            : titles.joined(separator: ", ")
    }

    /// Where the dish ends up: the last part with a place, and failing that
    /// what the lines say. A bowl only when there's nothing else, since it's
    /// nearly always on the way to somewhere — and "For bowls" is only how
    /// it's served.
    static func place(of note: RecipeNote) -> RecipePlace? {
        let places = note.groups.compactMap(\.place)
        if let last = places.last(where: { $0 != .bowl }) { return last }
        let said = RecipePlaceFinder.lastPlace(inLines: note.lines.filter { $0.link == nil }.map(\.text))
        return places.isEmpty || (said != nil && said != .bowl) ? said : .bowl
    }
}

/// A way's line that's word for word in every other way too.
public enum RecipeWaysCompared {
    /// The texts every one of `notes` has. Empty with fewer than two.
    public static func sharedLines(_ notes: [RecipeNote]) -> Set<String> {
        guard notes.count >= 2, let first = notes.first else { return [] }
        return notes.dropFirst().reduce(Set(first.lines.map(\.text))) { $0.intersection($1.lines.map(\.text)) }
            .filter { !$0.isEmpty }
    }

    /// What's said beside one.
    public static func label(wayCount: Int) -> String { wayCount == 2 ? "both ways" : "every way" }
}
