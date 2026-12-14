import Foundation

/// One line of a note, exactly as it was typed.
public struct RecipeLine: Identifiable, Equatable, Sendable {
    /// Its line number in the note, from zero.
    public let id: Int
    /// The whole line, indent and marker included.
    public let raw: String
    /// The marker as typed: "*", "1.)", a second "6.)". Nil for plain text.
    public let marker: String?
    /// What's after the marker. The words on screen.
    public let text: String
    /// How deep it sits under the lines around it: 0, or 1 for a bullet under a bullet.
    public let level: Int
    public let marks: [RecipeMark]
    /// Set when the line is a web address, or "Title: address".
    public let link: RecipeLink?
    /// "scrape bowl into pan": which place goes into which, when the line
    /// names both and there is such a bowl further up. Nil otherwise.
    public internal(set) var transfer: RecipeTransfer?
    /// Whether the note left a blank line above this one.
    public let hasBlankAbove: Bool

    /// The number as typed, repeats and gaps included: "6" for a second
    /// "6.)". Nil for a bullet.
    public var number: String? {
        guard let marker else { return nil }
        let digits = marker.filter(\.isNumber)
        return digits.isEmpty ? nil : digits
    }

    public var segments: [RecipeSegment] { RecipeMarkScanner.segments(of: text, marks: marks) }

    public var startsNightBefore: Bool { marks.contains { $0.kind == .nightBefore } }
}

/// A web address in a note, with the title typed in front of it if there is one.
public struct RecipeLink: Equatable, Sendable {
    /// The address as typed.
    public let address: String
    public let url: URL
    /// "Garlic Bread" in "Garlic Bread: https://…", as typed and without the colon.
    public let title: String?

    /// "youtube.com".
    public var host: String {
        let host = url.host() ?? address
        return host.lowercased().hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// YouTube says Watch; everything else says Open.
    public var isVideo: Bool {
        let host = host.lowercased()
        return host == "youtu.be" || host == "youtube.com" || host.hasSuffix(".youtube.com")
    }
}

/// A heading, as typed. On screen it loses its trailing colon and any `**`.
public struct RecipeHeading: Identifiable, Equatable, Sendable {
    /// Its line number in the note.
    public let id: Int
    public let raw: String
    public let title: String

    /// What a correction is kept under: the words, whatever their case or spacing.
    public var key: String { Self.key(title) }

    public static func key(_ title: String) -> String {
        title.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

/// Lines under one "Ingredients" or "Method", or under neither.
public struct RecipeBlock: Identifiable, Equatable, Sendable {
    public let id: Int
    public let subheading: RecipeHeading?
    public internal(set) var lines: [RecipeLine]
}

/// One part of a recipe: "Pan", "Bowl", "For the sauce", or lines that came
/// with no heading.
public struct RecipeGroup: Identifiable, Equatable, Sendable {
    /// Its place in the note, from zero.
    public internal(set) var id: Int
    /// Headings with nothing of their own directly above this one: "Assembly"
    /// over "For tacos". A small label, not an empty card.
    public let labels: [RecipeHeading]
    public let heading: RecipeHeading?
    public internal(set) var blocks: [RecipeBlock]
    /// The place its heading names, or the one the person picked.
    public internal(set) var place: RecipePlace?
    /// `place` came from the part this one carries on, not from its own
    /// heading: "Final", with the bowl going into the pan.
    public internal(set) var inheritsPlace = false
    /// The person picked the plain list icon, so nothing is inherited.
    public internal(set) var refusesPlace = false
    /// The group this one's contents go into, and the group its line joins at
    /// — on the art board the bowl goes into the pan, and joins at Final.
    public internal(set) var goesInto: Int?
    public internal(set) var joinsAt: Int?

    public var lines: [RecipeLine] { blocks.flatMap(\.lines) }

    /// Lines with something to read on them.
    public var shownLines: [RecipeLine] { lines.filter { !$0.text.isEmpty } }

    public var hasSubheadings: Bool { blocks.contains { $0.subheading != nil } }

    /// Only web addresses: shown as link cards, not as a station.
    public var isOnlyLinks: Bool {
        heading == nil && !shownLines.isEmpty && shownLines.allSatisfy { $0.link != nil }
    }

    /// "Assembly: For tacos", or "Pan". Nil for lines with no heading.
    public var title: String? {
        guard let heading else { return nil }
        return (labels.map(\.title) + [heading.title]).joined(separator: ": ")
    }
}

/// A recipe's note, read. Made afresh from the text every time it's shown and
/// never stored, so nothing the parser gets wrong can lose a word, and a better
/// parser improves every recipe already written.
public struct RecipeNote: Equatable, Sendable {
    public let groups: [RecipeGroup]

    public static func parse(_ text: String, corrections: RecipeCorrections = RecipeCorrections()) -> RecipeNote {
        RecipeNoteParser.parse(text, corrections: corrections)
    }

    public var lines: [RecipeLine] { groups.flatMap(\.lines) }

    /// Nothing written at all.
    public var isEmpty: Bool { groups.isEmpty }

    /// Only web addresses, nothing to cook from.
    public var isOnlyLinks: Bool { !groups.isEmpty && groups.allSatisfy(\.isOnlyLinks) }

    public var hasText: Bool { !isEmpty && !isOnlyLinks }

    public var links: [RecipeLink] { lines.compactMap(\.link) }

    /// What has to be started the night before, in the note's own words.
    public var nightBeforeWords: [String] {
        groups.flatMap { group -> [String] in
            var words: [String] = []
            if let heading = group.heading, heading.saysNightBefore { words.append(heading.title) }
            return words + group.shownLines.filter(\.startsNightBefore).map(\.text)
        }
    }

    public var startsNightBefore: Bool { !nightBeforeWords.isEmpty }

    /// Every line of the note with something on it, headings included, in
    /// the order typed: what a test puts back together to prove nothing was
    /// lost.
    var typedLines: [String] {
        var raws: [(id: Int, raw: String)] = []
        for group in groups {
            raws += (group.labels + [group.heading].compactMap { $0 }).map { ($0.id, $0.raw) }
            for block in group.blocks {
                if let subheading = block.subheading { raws.append((subheading.id, subheading.raw)) }
                raws += block.lines.map { ($0.id, $0.raw) }
            }
        }
        return raws.sorted { $0.id < $1.id }.map(\.raw)
    }
}

extension RecipeHeading {
    var saysNightBefore: Bool {
        RecipeMarkScanner.marks(in: title).contains { $0.kind == .nightBefore }
    }
}
