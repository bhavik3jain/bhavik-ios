import Foundation

/// Reads a note once and remembers it. Every screen parses what it shows, and
/// the list parses every recipe at each letter typed into its search field.
@MainActor
enum RecipeReader {
    private static var notes: [String: RecipeNote] = [:]
    private static var lists: [String: GatherList] = [:]
    /// More notes than anyone keeps; past it, start again rather than grow.
    static let capacity = 500

    static func note(_ text: String, corrections encoded: String = "") -> RecipeNote {
        let key = encoded + "\u{0}" + text
        if let known = notes[key] { return known }
        let note = RecipeNote.parse(text, corrections: RecipeCorrections.decode(encoded))
        if notes.count >= capacity { notes.removeAll() }
        notes[key] = note
        return note
    }

    /// What to take out, which cooking mode asks for at every line turned and
    /// every box ticked.
    static func gather(_ text: String, corrections encoded: String = "") -> GatherList {
        let key = encoded + "\u{0}" + text
        if let known = lists[key] { return known }
        let list = GatherList(note(text, corrections: encoded), corrections: RecipeCorrections.decode(encoded))
        if lists.count >= capacity { lists.removeAll() }
        lists[key] = list
        return list
    }
}

@MainActor
extension SharedRecipeWay {
    var parsed: RecipeNote { RecipeReader.note(note, corrections: correctionsEncoded) }
    var gathered: GatherList { RecipeReader.gather(note, corrections: correctionsEncoded) }
    /// Where this way is, for what's kept on this device only.
    var uri: String { objectID.uriRepresentation().absoluteString }
}

@MainActor
extension SharedRecipe {
    var uri: String { objectID.uriRepresentation().absoluteString }
    var outline: RecipeOutline { RecipeOutline(notes: orderedWays.map(\.parsed)) }

    /// What has to be started the evening before: `way`'s own words, or any
    /// other way's when it has none.
    func nightBeforeWords(preferring way: SharedRecipeWay? = nil) -> [String] {
        if let words = way?.parsed.nightBeforeWords, !words.isEmpty { return words }
        return orderedWays.map(\.parsed.nightBeforeWords).last { !$0.isEmpty } ?? []
    }

    /// What a reminder set with `words` should say now. The same, while any way
    /// still says it: the recipe opening on its last way had put that one's
    /// words in a reminder set from the first.
    func currentWords(for words: String) -> String {
        let said = orderedWays.map { $0.parsed.nightBeforeWords.joined(separator: "\n") }
        return said.contains(words) ? words : nightBeforeWords().joined(separator: "\n")
    }
}
