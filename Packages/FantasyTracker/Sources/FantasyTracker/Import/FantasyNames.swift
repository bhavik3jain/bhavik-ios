import Foundation

/// Telling whether two ways of writing a name are the same person.
enum FantasyNames {
    /// What names are compared by: no case, accents or stray spaces.
    static func key(_ name: String) -> String {
        name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }

    /// One is the start of the other: a short form, or a surname added later.
    static func isPrefix(_ lhs: String, _ rhs: String) -> Bool {
        !lhs.isEmpty && !rhs.isEmpty && (lhs.hasPrefix(rhs) || rhs.hasPrefix(lhs))
    }

    enum Match: Equatable, Sendable {
        case exact
        /// Another spelling already known for them.
        case alias
        /// Only the start of the name fits, and only theirs.
        case prefix
        /// Nobody fits, or more than one does.
        case none
    }

    struct Candidate: Equatable, Sendable {
        let id: String
        let name: String
        var aliases: [String] = []
    }

    /// The one person `written` can mean. Two who fit equally well are no
    /// match at all: better asked about than guessed.
    static func find(_ written: String, among people: [Candidate]) -> (id: String, match: Match)? {
        let key = key(written)
        guard !key.isEmpty else { return nil }
        // Two people of the same name are copies two devices made; the first
        // is as good as the other.
        if let exact = people.first(where: { self.key($0.name) == key }) { return (exact.id, .exact) }
        let known = people.filter { $0.aliases.contains { self.key($0) == key } }
        if known.count == 1 { return (known[0].id, .alias) }
        let close = people.filter { person in ([person.name] + person.aliases).contains { isPrefix(self.key($0), key) } }
        return close.count == 1 ? (close[0].id, .prefix) : nil
    }
}
