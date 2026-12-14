import Foundation

/// What a pasted note turns into before it's saved: its name taken off the
/// top, and two ways of making it told apart.
public enum RecipePaste {
    /// Longer than this, a first line is the recipe's first sentence rather
    /// than its name.
    static let longestName = 80

    /// The name in a note's first line, and the note without that line —
    /// and without nothing else. Nil when the first line is a bullet, a web
    /// address or a heading, which are the recipe itself.
    ///
    /// "Garlic Bread: https://…" gives the name and leaves the address.
    public static func name(in text: String) -> (name: String, note: String)? {
        guard let first = RecipeTokenizer.tokens(of: text).first, first.marker == nil else { return nil }
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        let line = lines[first.index]

        if let link = first.link {
            guard let title = link.title else { return nil }
            return (title, String(text[..<line.startIndex]) + link.address + String(text[line.endIndex...]))
        }
        guard !first.text.hasSuffix(":"), !first.text.hasSuffix(":**"), first.text.count <= longestName,
              first.text.contains(where: { $0.isLetter || $0.isNumber }) else { return nil }
        let after = line.endIndex < text.endIndex ? text.index(after: line.endIndex) : text.endIndex
        return (RecipeTokenizer.title(of: first.text), String(text[..<line.startIndex]) + String(text[after...]))
    }

    /// A note with no headings whose numbers start again at 1 after a blank
    /// line is probably the same dish written down twice. The ways it would
    /// make, each exactly as typed, or nil. Only ever offered: the person
    /// decides.
    public static func ways(in note: String) -> [String]? {
        let tokens = RecipeTokenizer.tokens(of: note)
        guard !tokens.contains(where: { $0.heading != nil }) else { return nil }
        let numbers = tokens.map { token in token.marker.flatMap { Int($0.filter(\.isNumber)) } }
        guard numbers.first == 1 else { return nil }

        var starts = [0]
        for index in tokens.indices.dropFirst()
        where numbers[index] == 1 && tokens[index].hasBlankAbove && index - starts[starts.count - 1] >= 2 {
            starts.append(index)
        }
        guard starts.count >= 2, tokens.count - starts[starts.count - 1] >= 2 else { return nil }

        let lines = note.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        return starts.enumerated().map { position, start in
            let end = position + 1 < starts.count ? starts[position + 1] : tokens.count
            return String(note[lines[tokens[start].index].startIndex..<lines[tokens[end - 1].index].endIndex])
        }
    }
}
