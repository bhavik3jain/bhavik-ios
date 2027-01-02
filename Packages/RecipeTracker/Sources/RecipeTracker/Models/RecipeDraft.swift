import Core
import CoreData
import Foundation

/// What's in the editor, before any of it is saved. Nothing reaches the store
/// until Done: every save uploads, and may alert the partner.
struct RecipeDraft: Equatable {
    enum Subject: Equatable, Sendable {
        case newRecipe
        /// One of a recipe's ways, and the recipe's name with it.
        case edit
        /// Another way of making a recipe that's already there.
        case anotherWay
    }

    let subject: Subject
    var name: String
    var note: String
    var corrections: RecipeCorrections
    /// The person said the note is the same dish written down twice.
    var isTwoWays = false
    /// What to do ahead of cooking it. The recipe's and not the way's.
    var prep: [PrepStep]

    private let startingName: String
    private var startingNote: String
    private let startingCorrections: RecipeCorrections
    private let startingPrep: [PrepStep]

    init(_ subject: Subject, name: String = "", note: String = "", corrections: RecipeCorrections = RecipeCorrections(), prep: [PrepStep] = []) {
        self.subject = subject
        self.name = name
        self.note = note
        self.corrections = corrections
        startingName = name
        startingNote = note
        startingCorrections = corrections
        self.prep = prep
        startingPrep = prep
    }

    // MARK: - What it comes to

    private var typedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// A new recipe with no name typed takes it off the top of its note.
    private var firstLine: (name: String, note: String)? {
        subject == .newRecipe && typedName.isEmpty ? RecipePaste.name(in: note) : nil
    }

    var title: String { firstLine?.name ?? typedName }

    /// The note as it will be saved: without its first line, when that line
    /// became the name, and otherwise character for character.
    var written: String { firstLine?.note ?? note }

    var offeredWays: [String]? { RecipePaste.ways(in: written) }

    /// The notes it will be saved as.
    var notes: [String] { isTwoWays ? offeredWays ?? [written] : [written] }

    var hasChanges: Bool {
        name != startingName || note != startingNote || corrections != startingCorrections || isTwoWays || prep != startingPrep
    }

    var canSave: Bool {
        let hasNote = written.contains { !$0.isWhitespace }
        switch subject {
        case .newRecipe: return hasNote || !title.isEmpty
        case .edit: return !title.isEmpty
        case .anotherWay: return hasNote
        }
    }

    /// What the note says has to start the night before, as steps to add: only
    /// ever offered, since what it says may not be how this household does it.
    /// Nothing that's there already in other words.
    func suggestedPrep(from lines: [String]) -> [PrepStep] {
        PrepStep.suggested(fromNightBefore: lines).filter { suggested in
            !prep.contains { $0.timing == suggested.timing && ($0.isSaid(in: suggested.title) || $0.isSame(as: suggested)) }
        }
    }

    // MARK: - Changing it

    /// Moves the name off the top of the note and into its own field, where it
    /// can be changed. Typing a name with it still in the note would leave the
    /// old one behind as the recipe's first line.
    mutating func takeName() {
        guard let firstLine else { return }
        name = firstLine.name
        note = firstLine.note
    }

    /// Puts pasted text in: the whole note when there is none, else under what's
    /// there.
    mutating func paste(_ text: String) {
        guard !text.isEmpty else { return }
        if note.contains(where: { !$0.isWhitespace }) {
            note += (note.last?.isNewline == true ? "" : "\n") + text
        } else {
            note = text
            takeName()
        }
    }

    /// A fresh line under what's there, to start typing on: after a link the
    /// first words would otherwise have become part of its address. Not a change
    /// by itself, so Cancel has nothing to ask about.
    mutating func startNewLine() {
        guard let last = note.last, !last.isNewline else { return }
        note += "\n"
        startingNote = note
    }

    /// The note's line number for a line of `written`, which has one fewer
    /// above it once the name has gone.
    func lineInNote(_ line: Int) -> Int {
        let lines = note.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        let remaining = written.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        guard remaining.count < lines.count,
              let named = lines.firstIndex(where: { $0.contains { !$0.isWhitespace } }) else { return line }
        return line >= named ? line + 1 : line
    }

    // MARK: - Saving

    /// Writes it into the store's objects. The caller saves, once.
    /// - Returns: the recipe, and the way that was written.
    @MainActor
    @discardableResult
    func apply(
        to recipe: SharedRecipe?,
        way: SharedRecipeWay?,
        cookbook: () -> SharedCookbook,
        asOf now: Date = .now
    ) -> (recipe: SharedRecipe, way: SharedRecipeWay) {
        let target = recipe ?? SharedRecipe(name: title, cookbook: cookbook(), asOf: now)
        if subject == .edit, target.name != title {
            target.name = title
            target.updatedAt = now
        }
        if subject != .anotherWay, prep != startingPrep {
            target.prep = prep.written
            target.updatedAt = now
        }
        let notes = notes
        let first: SharedRecipeWay
        if subject == .edit, let way {
            way.update(note: notes[0], corrections: corrections, asOf: now)
            first = way
        } else {
            first = target.addWay(note: notes[0], corrections: corrections, asOf: now)
            if recipe != nil { target.updatedAt = now }
        }
        for note in notes.dropFirst() {
            target.addWay(note: note, corrections: corrections, asOf: now)
        }
        if notes.count > 1 { target.updatedAt = now }
        return (target, first)
    }
}

/// "No heading on these three. Put them:" — asked when a note starts with
/// lines of no part, and has parts they could belong to.
struct FirstLinesChoice: Equatable, Sendable {
    struct Option: Equatable, Identifiable, Sendable {
        /// The heading's key, kept in `RecipeCorrections.firstLines`.
        let id: String
        let title: String
    }

    let question: String
    /// "On their own", the choice of no part.
    let alone: String
    let options: [Option]
    /// Nil for on their own.
    let selected: String?
    /// The part it's asked under: the lines' own, or the one they were put in.
    let groupID: Int

    init?(note: String, corrections: RecipeCorrections) {
        let plain = RecipeNote.parse(note)
        guard let first = plain.groups.first, first.heading == nil, !first.isOnlyLinks else { return nil }
        var options: [Option] = []
        for heading in plain.groups.compactMap(\.heading) where !options.contains(where: { $0.id == heading.key }) {
            options.append(Option(id: heading.key, title: heading.title))
        }
        guard !options.isEmpty else { return nil }
        self.options = options
        let selected = options.first { $0.id == corrections.firstLines }?.id
        self.selected = selected
        groupID = selected.flatMap { key in
            RecipeNote.parse(note, corrections: corrections).groups.first { $0.heading?.key == key }?.id
        } ?? 0
        question = Self.question(lines: first.shownLines.count)
        alone = first.shownLines.count == 1 ? "On its own" : "On their own"
    }

    static func question(lines count: Int) -> String {
        guard count > 1 else { return "No heading on this one. Put it:" }
        let words = ["two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"]
        let number = words.indices.contains(count - 2) ? words[count - 2] : "\(count)"
        return "No heading on these \(number). Put them:"
    }
}
