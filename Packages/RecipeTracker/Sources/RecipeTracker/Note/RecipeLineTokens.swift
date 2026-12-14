import Foundation

/// A line cut into the pieces it's laid out in: words, and the chips that
/// stand among them. Only for a line with a chip in it; any other is one run
/// of text, which wraps better than words placed one by one.
struct RecipeLineToken: Identifiable, Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case word(isAmount: Bool)
        /// `mark` is which of the line's times this is, from zero.
        case time(RecipeTime, mark: Int)
        case nightBefore
        /// The small bowl-to-pan picture after "scrape bowl into pan".
        case transfer(RecipeTransfer)
    }

    let id: Int
    let text: String
    let kind: Kind
    /// Whether the note has a space in front of it. "(" and the chip after it
    /// don't, so the line never breaks between them.
    let hasSpaceBefore: Bool

    static func needsTokens(_ line: RecipeLine) -> Bool {
        line.transfer != nil || line.marks.contains { $0.kind != .amount }
    }

    static func tokens(of line: RecipeLine) -> [RecipeLineToken] {
        var tokens: [RecipeLineToken] = []
        var space = false
        var times = 0
        func add(_ text: String, _ kind: Kind) {
            tokens.append(RecipeLineToken(id: tokens.count, text: text, kind: kind, hasSpaceBefore: space))
            space = false
        }
        for segment in line.segments {
            switch segment.mark?.kind {
            case .time(let time):
                add(segment.text, .time(time, mark: times))
                times += 1
            case .nightBefore:
                add(segment.text, .nightBefore)
            case .amount, nil:
                var word = ""
                func endWord() {
                    if !word.isEmpty { add(word, .word(isAmount: segment.mark != nil)) }
                    word = ""
                }
                for character in segment.text {
                    if character.isWhitespace {
                        endWord()
                        space = true
                    } else {
                        word.append(character)
                    }
                }
                endWord()
            }
        }
        if let transfer = line.transfer {
            space = true
            add("", .transfer(transfer))
        }
        return tokens
    }
}

extension RecipeLine {
    /// Its times, in order: what a timer's place counts.
    var times: [(text: String, time: RecipeTime)] {
        marks.compactMap { mark in mark.time.map { (String(text[mark.range]), $0) } }
    }
}
