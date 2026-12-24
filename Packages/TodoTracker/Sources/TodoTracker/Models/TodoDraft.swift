import Foundation

/// A to-do being edited. Nothing reaches the store until Done.
struct TodoDraft: Equatable {
    var title = ""
    var notes = ""
    var day: TodoDay?

    /// Without the spaces and line breaks around it; nil when nothing's left,
    /// which is never a to-do.
    static func title(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// What's in an "Add to-do" field: each line someone has pressed Return on,
    /// or pasted, is one to-do, and the last is still being typed.
    static func entry(_ typed: String) -> (finished: [String], rest: String) {
        let lines = typed.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        return (lines.dropLast().compactMap(title), lines.last ?? "")
    }

    var canSave: Bool { Self.title(title) != nil }
}

extension TodoDraft {
    init(_ item: SharedTodoItem) {
        self.init(title: item.title, notes: item.notes, day: item.day)
    }
}
