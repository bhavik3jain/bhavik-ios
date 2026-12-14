import Foundation

/// What the person changed about how a note is read: a part's icon, what it
/// goes into, which part the first lines belong to when they have no heading of
/// their own, and what is or isn't something to take out before cooking.
///
/// Kept as JSON in `SharedRecipeWay.correctionsEncoded`, under the heading's or
/// the line's words rather than its position, so it survives the note being
/// edited. A correction whose words have gone does nothing. Anything unreadable —
/// another version's keys, a broken string — is ignored, never an error: the
/// note is the recipe, and this only dresses it.
public struct RecipeCorrections: Codable, Equatable, Sendable {
    /// `places` value for "no place, the plain list icon".
    static let noPlace = "none"
    /// `goesInto` value for "nothing", when the parser thought otherwise.
    static let nothing = ""

    /// Heading key to `RecipePlace` raw value, or `noPlace`.
    private(set) var places: [String: String] = [:]
    /// Heading key to the heading key it goes into, or `nothing`.
    private(set) var goesInto: [String: String] = [:]
    /// The heading key the unheaded first lines belong under. Nil leaves them
    /// on their own.
    public var firstLines: String?
    /// "Not Something to Take Out".
    private(set) var leftOut: [LeftOut] = []
    /// What the person added to the Gather checklist, in their words and order.
    public private(set) var added: [String] = []

    public init() {}

    public var isEmpty: Bool {
        places.isEmpty && goesInto.isEmpty && firstLines == nil && leftOut.isEmpty && added.isEmpty
    }

    // MARK: - Reading and changing

    /// What the person said about a part's place.
    public enum PlaceChoice: Equatable, Hashable, Sendable {
        /// Nothing: read it from the heading.
        case automatic
        case place(RecipePlace)
        case none
    }

    public func place(forHeading key: String) -> PlaceChoice {
        guard let raw = places[key] else { return .automatic }
        if raw == Self.noPlace { return .none }
        return RecipePlace(rawValue: raw).map(PlaceChoice.place) ?? .automatic
    }

    public mutating func setPlace(_ choice: PlaceChoice, forHeading key: String) {
        switch choice {
        case .automatic: places[key] = nil
        case .place(let place): places[key] = place.rawValue
        case .none: places[key] = Self.noPlace
        }
    }

    /// What the person said a part goes into.
    public enum GoesIntoChoice: Equatable, Hashable, Sendable {
        /// Nothing said: read it from the lines.
        case automatic
        case nothing
        case heading(String)
    }

    public func goesInto(forHeading key: String) -> GoesIntoChoice {
        guard let target = goesInto[key] else { return .automatic }
        return target == Self.nothing ? .nothing : .heading(target)
    }

    public mutating func setGoesInto(_ choice: GoesIntoChoice, forHeading key: String) {
        switch choice {
        case .automatic: goesInto[key] = nil
        case .nothing: goesInto[key] = Self.nothing
        case .heading(let target): goesInto[key] = target
        }
    }

    // MARK: - What to take out

    /// One thing of one line that isn't to be taken out, by `RecipeHeading.key`
    /// of each, so a capital changed later doesn't bring it back.
    struct LeftOut: Codable, Equatable, Sendable {
        var line: String
        /// One line can give several: "(oil, leeks, stock)".
        var item: String
        /// The heading it's under, "" for none. Oil left out of the pan's list is
        /// still wanted in the pot's.
        var part: String
    }

    /// Whether the person took `item` off the list.
    /// - Parameter headings: the keys of the headings the note has now. One that
    ///   has been renamed can't be what tells two lines apart any more.
    func leavesOut(_ item: GatherList.Item, headings: Set<String>) -> Bool {
        guard let wanted = Self.leftOut(item) else { return false }
        return leftOut.contains {
            $0.line == wanted.line && $0.item == wanted.item
                && ($0.part == wanted.part || (!$0.part.isEmpty && !headings.contains($0.part)))
        }
    }

    /// Takes an item off the list: one read from the note is remembered as not
    /// wanted, one the person added just goes.
    public mutating func leaveOut(_ item: GatherList.Item) {
        guard let entry = Self.leftOut(item) else {
            added.removeAll { RecipeHeading.key($0) == RecipeHeading.key(item.text) }
            return
        }
        if !leftOut.contains(entry) { leftOut.append(entry) }
    }

    public mutating func putBack(_ item: GatherList.Item) {
        guard let entry = Self.leftOut(item) else { return }
        if leftOut.contains(entry) {
            leftOut.removeAll { $0 == entry }
        } else {
            leftOut.removeAll { $0.line == entry.line && $0.item == entry.item }
        }
    }

    /// Adds something in the person's own words. Nothing for blank ones, or for
    /// what they've added before.
    public mutating func add(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !added.contains(where: { RecipeHeading.key($0) == RecipeHeading.key(text) }) else { return }
        added.append(text)
    }

    private static func leftOut(_ item: GatherList.Item) -> LeftOut? {
        item.line.map { LeftOut(line: RecipeHeading.key($0), item: RecipeHeading.key(item.text), part: item.part) }
    }

    // MARK: - Storing

    /// Never fails: an empty or unreadable string is no corrections.
    public static func decode(_ encoded: String) -> RecipeCorrections {
        guard !encoded.isEmpty, let data = encoded.data(using: .utf8) else { return RecipeCorrections() }
        return (try? JSONDecoder().decode(RecipeCorrections.self, from: data)) ?? RecipeCorrections()
    }

    /// "" when there are none. Keys sorted, so the same corrections are always
    /// the same string and saving them again isn't a change to sync.
    public var encoded: String {
        guard !isEmpty else { return "" }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(self) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    private enum CodingKeys: String, CodingKey {
        case places, goesInto, firstLines, leftOut, added
    }

    /// Key by key, so one value of the wrong type loses itself and not the rest.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        places = Self.strings(container, .places)
        goesInto = Self.strings(container, .goesInto)
        firstLines = (try? container.decodeIfPresent(String.self, forKey: .firstLines)) ?? nil
        leftOut = Self.list(container, .leftOut)
        added = Self.list(container, .added)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if !places.isEmpty { try container.encode(places, forKey: .places) }
        if !goesInto.isEmpty { try container.encode(goesInto, forKey: .goesInto) }
        try container.encodeIfPresent(firstLines, forKey: .firstLines)
        if !leftOut.isEmpty { try container.encode(leftOut, forKey: .leftOut) }
        if !added.isEmpty { try container.encode(added, forKey: .added) }
    }

    private struct Tolerant<Value: Decodable>: Decodable {
        let value: Value?
        init(from decoder: Decoder) throws {
            value = try? decoder.singleValueContainer().decode(Value.self)
        }
    }

    private static func strings(_ container: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> [String: String] {
        ((try? container.decodeIfPresent([String: Tolerant<String>].self, forKey: key)) ?? nil)?.compactMapValues(\.value) ?? [:]
    }

    private static func list<Value: Decodable>(_ container: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> [Value] {
        ((try? container.decodeIfPresent([Tolerant<Value>].self, forKey: key)) ?? nil)?.compactMap(\.value) ?? []
    }
}
