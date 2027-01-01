import Foundation

/// The note a league gets kept in, read season by season: a heading with the
/// year, checkboxes for who's in and what it costs, and a table of who won
/// each week. Only reads what's written; who each name belongs to is
/// `FantasyImportPlan`'s to work out.
enum FantasyNote {
    struct Season: Equatable, Sendable {
        let year: Int
        var members: [Member] = []
        var buyIn: Int?
        var weeklyPrize: Int?
        var runnerUpPrize: Int?
        var rows: [Row] = []
        var weekCount = SharedFantasySeason.defaultWeekCount
        var draftDate: Date?
        var draftOrderNote = ""
        var leagueLink = ""
        var notes = ""
        /// Totals somebody added up by hand. Never results: only compared
        /// with what the table comes to.
        var totals: [Total] = []
        /// Lines whose amount was read but had a question mark after it.
        var unsure: [String] = []
        /// Whether a line with a password in it was left out.
        var droppedPassword = false
    }

    struct Member: Equatable, Sendable {
        let name: String
        let isPaid: Bool
    }

    /// One line of the table. No winners is a week still undecided.
    struct Row: Equatable, Sendable {
        let slot: FantasySlot
        let winners: [String]
        let isPaid: Bool
    }

    struct Total: Equatable, Sendable {
        let kind: FantasySlot.Kind
        let name: String
        let cents: Int
    }

    /// Every season in `text`, in the order they're written. Anything above
    /// the first heading belongs to none of them.
    static func parse(_ text: String, calendar: Calendar = .current) -> [Season] {
        var readers: [Reader] = []
        for line in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            // Notes writes some of its spaces as non-breaking ones.
            let line = String(line).replacingOccurrences(of: "\u{00A0}", with: " ")
            if let year = heading(line) {
                readers.append(Reader(year: year, calendar: calendar))
            } else if !readers.isEmpty {
                readers[readers.count - 1].read(line)
            }
        }
        return readers.map { $0.finished() }
    }

    /// The year of a line like "Fantasy Football 2021".
    static func heading(_ line: String) -> Int? {
        let text = line.trimmingCharacters(in: CharacterSet(charactersIn: "#*_: ").union(.whitespaces))
        let lower = text.lowercased()
        guard !line.contains("["), !line.contains("\t"), text.split(separator: " ").count <= 8,
              lower.contains("fantasy") || lower.contains("football"),
              let match = text.firstMatch(of: /(?:^|\D)((?:19|20)\d\d)$/) else { return nil }
        return Int(match.1)
    }

    // MARK: - Words and amounts

    /// The first amount in `text`, in cents. One written as money wins over a
    /// bare number, and "2nd" is no number at all.
    static func amount(in text: String, mustLookLikeMoney: Bool = false) -> Int? {
        var bare: Int?
        let pattern = /(\$\s?)?(\d{1,3}(?:,\d{3})+|\d{1,6})(?:\.(\d{1,2}))?(?![\d])(\s?(?:dollars?|bucks|usd|\$))?/.ignoresCase()
        for match in text.matches(of: pattern) {
            let rest = text[match.range.upperBound...]
            let before = text[..<match.range.lowerBound].last
            let isMoney = match.1 != nil || match.4 != nil
            if !isMoney, rest.first?.isLetter == true || before?.isLetter == true || rest.first == "%" || rest.first == ":" { continue }
            guard let whole = Int(match.2.replacing(",", with: "")) else { continue }
            let fraction = match.3.map { $0.count == 1 ? "\($0)0" : String($0) } ?? "0"
            let cents = whole * 100 + (Int(fraction) ?? 0)
            if isMoney { return cents }
            bare = bare ?? cents
        }
        return mustLookLikeMoney ? nil : bare
    }

    /// What follows `pattern`'s first match, or failing that what's before it.
    private static func amount(near pattern: some RegexComponent, in text: String, mustLookLikeMoney: Bool) -> Int? {
        guard let match = text.firstMatch(of: pattern) else { return nil }
        return amount(in: String(text[match.range.upperBound...]), mustLookLikeMoney: mustLookLikeMoney)
            ?? amount(in: String(text[..<match.range.lowerBound]), mustLookLikeMoney: mustLookLikeMoney)
    }

    private static func isYes(_ text: String) -> Bool {
        ["yes", "y", "x", "true", "paid", "done", "✓", "✔", "✅"].contains(text.trimmingCharacters(in: .whitespaces).lowercased())
    }

    private static func isYesOrNo(_ text: String) -> Bool {
        isYes(text) || ["no", "n", "false", "unpaid", "not yet"].contains(text.trimmingCharacters(in: .whitespaces).lowercased())
    }

    // MARK: - One season

    private struct Reader {
        private enum Part { case none, members, table, totals(FantasySlot.Kind) }

        private var season: Season
        private let calendar: Calendar
        private var part = Part.none
        private var notes: [String] = []
        private var orderNotes: [String] = []
        private var expectsPassword = false
        private var expectsLink = false

        init(year: Int, calendar: Calendar) {
            season = Season(year: year)
            self.calendar = calendar
        }

        mutating func read(_ line: String) {
            let text = line.trimmingCharacters(in: .whitespaces)
            // Not `text`: a table row with nothing filled in is all tabs.
            guard !text.isEmpty else { return }
            if expectsPassword {
                expectsPassword = false
                return
            }
            if text.lowercased().contains(/passw(?:or)?d|passcode|\bpwd\b/) {
                season.droppedPassword = true
                // Written on the line after instead.
                expectsPassword = text.hasSuffix(":")
                return
            }
            if readTableRow(line) || readCheckbox(text) || readHeading(text) || readLink(text) || readTotal(text) || readPlainRule(text) { return }
            if case .members = part, let bullet = text.firstMatch(of: /^[-*•]\s+(.+)$/), isName(String(bullet.1)) {
                season.members.append(Member(name: tidy(String(bullet.1)), isPaid: false))
                return
            }
            readProse(text)
        }

        func finished() -> Season {
            var season = season
            season.notes = notes.joined(separator: "\n")
            season.draftOrderNote = orderNotes.joined(separator: "\n")
            let last = season.rows.compactMap(\.slot.week).max() ?? 0
            let isOver = season.rows.contains { $0.slot == .champion && !$0.winners.isEmpty }
            // The table can be filled in as the year goes, so one that stops
            // short only means a short season once somebody has won it.
            if last > SharedFantasySeason.defaultWeekCount || (isOver && last > 0) { season.weekCount = last }
            return season
        }

        // MARK: Lines

        private mutating func readTableRow(_ line: String) -> Bool {
            guard let cells = cells(line) else { return false }
            let first = cells[0].lowercased()
            if first == "week" || first == "wk" || first.firstMatch(of: /^week\s+winner/) != nil {
                part = .table
                return true
            }
            guard let slot = slot(first) else { return false }
            if cells.count < 2 {
                // A row nobody has filled in, which only the table has.
                guard case .table = part else { return false }
            }
            part = .table
            var winner = cells.count > 1 ? cells[1] : ""
            var paid = cells.count > 2 ? cells[2] : ""
            // Spaces for columns leave no gap where the winner isn't.
            if cells.count == 2, FantasyNote.isYesOrNo(winner) { (winner, paid) = ("", winner) }
            season.rows.append(Row(slot: slot, winners: winners(winner), isPaid: FantasyNote.isYes(paid)))
            return true
        }

        private func cells(_ line: String) -> [String]? {
            func trimmed(_ parts: [Substring]) -> [String] { parts.map { $0.trimmingCharacters(in: .whitespaces) } }
            if line.contains("|") {
                var text = line.trimmingCharacters(in: .whitespaces)[...]
                if text.hasPrefix("|") { text = text.dropFirst() }
                if text.hasSuffix("|") { text = text.dropLast() }
                let cells = trimmed(text.split(separator: "|", omittingEmptySubsequences: false))
                // The rule under a table's header says nothing.
                return cells.allSatisfy({ $0.allSatisfy { "-: ".contains($0) } }) ? ["week"] : cells
            }
            if line.contains("\t") {
                let cells = trimmed(line.split(separator: "\t", omittingEmptySubsequences: false))
                // Indented prose starts with a tab too.
                return cells[0].isEmpty ? nil : cells
            }
            let text = line.trimmingCharacters(in: .whitespaces)
            if let match = text.firstMatch(of: /^((?:week\s+)?\d{1,2})\s+(\S.*?)\s+(yes|no)$/.ignoresCase()) {
                return [String(match.1), String(match.2), String(match.3)]
            }
            return trimmed(text.replacing(/\s{2,}/, with: "\t").split(separator: "\t", omittingEmptySubsequences: false))
        }

        private func slot(_ cell: String) -> FantasySlot? {
            if let match = cell.wholeMatch(of: /(?:week|wk)?\s*(\d{1,2})\.?/), let week = Int(match.1), (1...25).contains(week) {
                return .week(week)
            }
            if cell.wholeMatch(of: /(?:finals?\s*)?(?:2nd|second)(?:\s+place)?|(?:finals?\s*)?runner[\s-]*up/) != nil { return .runnerUp }
            if cell.wholeMatch(of: /finals?|(?:finals?\s*)?(?:1st|first)(?:\s+place)?|champion(?:ship)?/) != nil { return .champion }
            return nil
        }

        /// More than one name in a cell is a tie.
        private func winners(_ cell: String) -> [String] {
            cell.replacing(/\s*(?:\/|&|,|\+|\band\b|\btie\b)\s*/.ignoresCase(), with: "\t")
                .split(separator: "\t").map { tidy(String($0)) }
                .filter { !$0.isEmpty && !["tbd", "tba", "n/a", "n", "a", "none", "?", "-", "–", "—"].contains($0.lowercased()) }
        }

        private mutating func readCheckbox(_ text: String) -> Bool {
            guard let match = text.firstMatch(of: /^(?:[-*•]\s*)?\[\s*([xX✓✔]?)\s*\]\s*(.*)$/) else { return false }
            let words = String(match.2).trimmingCharacters(in: .whitespaces)
            guard !words.isEmpty else { return true }
            if readRule(words, mustLookLikeMoney: false) {
                if words.contains("?") {
                    season.unsure.append(words)
                    notes.append(words)
                }
            } else if isName(words) {
                season.members.append(Member(name: tidy(words), isPaid: !match.1.isEmpty))
            } else {
                readProse(words)
            }
            return true
        }

        /// The amounts, from a line about one of them.
        private mutating func readRule(_ text: String, mustLookLikeMoney: Bool) -> Bool {
            var didRead = false
            func amount(_ pattern: some RegexComponent) -> Int? {
                FantasyNote.amount(near: pattern, in: text, mustLookLikeMoney: mustLookLikeMoney)
            }
            if let cents = amount(/buy[\s-]*in|entry fee/.ignoresCase()) {
                season.buyIn = season.buyIn ?? cents
                didRead = true
            }
            if let cents = amount(/runner[\s-]*up|(?:second|2nd) place/.ignoresCase()) {
                season.runnerUpPrize = season.runnerUpPrize ?? cents
                didRead = true
            }
            if let cents = amount(/high(?:est)?[\s-]*(?:points?|scor\w*)|top scor\w*|weekly (?:prize|winner|high)|(?:each|per|every) week/.ignoresCase()) {
                season.weeklyPrize = season.weeklyPrize ?? cents
                didRead = true
            }
            return didRead
        }

        /// "Buy-in: $40" without a checkbox: only at the start of a line and
        /// only with a dollar sign, so a sentence about money stays a note.
        private mutating func readPlainRule(_ text: String) -> Bool {
            let start = /^(?:[-*•]\s*)?(?:the\s+)?(?:buy[\s-]*in|entry fee|runner[\s-]*up|(?:second|2nd) place|high(?:est)?[\s-]*(?:points?|scor)|top scor|weekly (?:prize|winner|high))/.ignoresCase()
            guard text.firstMatch(of: start) != nil, text.split(separator: " ").count <= 10 else { return false }
            return readRule(text, mustLookLikeMoney: true)
        }

        private mutating func readHeading(_ text: String) -> Bool {
            guard text.hasSuffix(":") else { return false }
            let words = text.trimmingCharacters(in: CharacterSet(charactersIn: "#*_: ")).lowercased()
            switch words {
            case "members", "managers", "players", "teams", "who's in", "who’s in": part = .members
            case "winnings", "winners", "results", "weeks": part = .table
            case "rules": part = .none
            case "weekly winners", "weekly winnings", "weekly": part = .totals(.week)
            case "championship", "champion", "finals", "final": part = .totals(.champion)
            case "runner-up", "runner up", "runners-up", "second place", "2nd place": part = .totals(.runnerUp)
            default: return false
            }
            return true
        }

        private mutating func readLink(_ text: String) -> Bool {
            let lower = text.lowercased()
            let isAboutIt = lower.contains("link") && lower.contains("league")
            guard let url = text.firstMatch(of: /https?:\/\/\S+/.ignoresCase()) else {
                expectsLink = isAboutIt && text.hasSuffix(":")
                return expectsLink
            }
            defer { expectsLink = false }
            guard isAboutIt || (expectsLink && url.range == text.startIndex..<text.endIndex), season.leagueLink.isEmpty else { return false }
            season.leagueLink = String(url.0).trimmingCharacters(in: CharacterSet(charactersIn: ".,;)>"))
            return true
        }

        private mutating func readTotal(_ text: String) -> Bool {
            guard case .totals(let kind) = part else { return false }
            guard let match = text.firstMatch(of: /^(?:[-*•]\s+)?(\D+?)\s*(?:[-–—:=]+)\s*(\$?\s?\d[\d,]*(?:\.\d{1,2})?(?:\s*(?:dollars|bucks))?)$/),
                  let cents = FantasyNote.amount(in: String(match.2)), isName(String(match.1)) else { return false }
            season.totals.append(Total(kind: kind, name: tidy(String(match.1)), cents: cents))
            return true
        }

        private mutating func readProse(_ text: String) {
            // Whatever list was being read has ended.
            if case .totals = part { part = .none }
            let lower = text.lowercased()
            if lower.contains("draft") {
                if season.draftDate == nil { season.draftDate = draftDate(in: text) }
                if lower.contains("order") {
                    orderNotes.append(text)
                    return
                }
            }
            notes.append(text)
        }

        // MARK: Pieces

        private func tidy(_ name: String) -> String {
            name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }

        /// A few words with no figures and no full stop, rather than a rule.
        private func isName(_ text: String) -> Bool {
            let last = text.trimmingCharacters(in: .whitespaces).last
            return (1...4).contains(text.split(separator: " ").count)
                && !text.contains(where: \.isNumber) && !text.contains(":")
                && last != "?" && last != "!" && !(last == "." && text.split(separator: " ").count > 2)
        }

        private func draftDate(in text: String) -> Date? {
            let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
            let named = /\b(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)\.?\s+(\d{1,2})(?:st|nd|rd|th)?\b/.ignoresCase()
            let numbered = /\b(\d{1,2})\/(\d{1,2})\b/
            var parts = DateComponents(year: season.year)
            if let match = text.firstMatch(of: named), let index = months.firstIndex(of: String(match.1.lowercased().prefix(3))) {
                (parts.month, parts.day) = (index + 1, Int(match.2))
            } else if let match = text.firstMatch(of: numbered) {
                (parts.month, parts.day) = (Int(match.1), Int(match.2))
            } else {
                return nil
            }
            // No time written: the middle of the day, which is that day.
            (parts.hour, parts.minute) = (12, 0)
            if let match = text.firstMatch(of: /\b(\d{1,2})(?::(\d{2}))?\s*([ap])\.?m\b/.ignoresCase()), let hour = Int(match.1), (1...12).contains(hour) {
                parts.hour = hour % 12 + (match.3.lowercased() == "p" ? 12 : 0)
                parts.minute = match.2.flatMap { Int($0) } ?? 0
            } else if let match = text.firstMatch(of: /\b(\d{1,2}):(\d{2})\b/), let hour = Int(match.1), let minute = Int(match.2) {
                (parts.hour, parts.minute) = (hour, minute)
            }
            var gregorian = Calendar(identifier: .gregorian)
            gregorian.timeZone = calendar.timeZone
            // The calendar turns 31 September into 1 October, not nothing.
            guard parts.isValidDate(in: gregorian) else { return nil }
            return gregorian.date(from: parts)
        }
    }
}
