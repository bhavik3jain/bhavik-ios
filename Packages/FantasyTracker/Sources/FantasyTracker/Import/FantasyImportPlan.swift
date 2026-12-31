import Core
import Foundation

/// What importing a note would do, worked out before any of it is saved: who
/// each name belongs to, which seasons are new, and what looks wrong.
///
/// A name is matched exactly, then by a spelling already known, then by its
/// start if that fits only one person — first among that season's members,
/// then across every year. Anything but an exact match is listed in `links`
/// to be checked, and `choices` is how somebody changes one.
struct FantasyImportPlan: Equatable, Sendable {
    /// What somebody picked for a name, in place of the match.
    enum Choice: Hashable, Sendable {
        case person(id: String, name: String)
        case someoneNew
    }

    /// A name as it's written in one season.
    struct NameKey: Hashable, Sendable {
        let year: Int
        let written: String

        init(year: Int, written: String) {
            self.year = year
            self.written = FantasyNames.key(written)
        }
    }

    struct Person: Identifiable, Equatable, Sendable {
        let id: String
        var name: String
        var aliases: [String]
        let isNew: Bool

        var candidate: FantasyNames.Candidate { .init(id: id, name: name, aliases: aliases) }
    }

    /// One name that wasn't an exact match, and every year it's in.
    struct Link: Identifiable, Equatable, Sendable {
        let written: String
        let personID: String
        /// How it was matched the first year. After that it's a known spelling.
        let match: FantasyNames.Match
        /// Won something in a year they aren't listed as playing.
        let isMissingFromMembers: Bool
        var years: [Int]

        var id: String { "\(FantasyNames.key(written))|\(personID)|\(isMissingFromMembers)" }
        var keys: [NameKey] { years.map { NameKey(year: $0, written: written) } }
    }

    struct Member: Equatable, Sendable {
        let personID: String
        let isPaid: Bool
    }

    struct Win: Equatable, Sendable {
        let slot: FantasySlot
        let personID: String
        let isPaid: Bool
    }

    struct Season: Identifiable, Equatable, Sendable {
        /// Its place in the note, since one can be pasted in twice.
        let id: Int
        let note: FantasyNote.Season
        let isInApp: Bool
        let isRepeat: Bool
        let members: [Member]
        let wins: [Win]
        /// Every name written in it and whose it is.
        let spellings: [String: Set<String>]
        let ledger: SeasonLedger
        let notices: [String]

        var year: Int { note.year }
        var isIncludedByDefault: Bool { !isInApp && !isRepeat }

        /// "10 members · 14 weeks · Sam won".
        var detail: String {
            let decided = Set(wins.compactMap(\.slot.week)).count
            let weeks = decided == ledger.weekCount ? counted(decided, "week") : "\(decided) of \(ledger.weekCount) weeks"
            let champions = ledger.champions.map(\.name)
            return [
                counted(members.count, "member"),
                weeks,
                champions.isEmpty ? "No champion yet" : "\(champions.formatted(.list(type: .and))) won",
            ].joined(separator: " · ")
        }
    }

    /// Everyone, whether in the app already or only in the note.
    let people: [Person]
    /// Newest first.
    let seasons: [Season]
    let links: [Link]

    var defaultSelection: Set<Int> { Set(seasons.filter(\.isIncludedByDefault).map(\.id)) }

    func person(_ id: String) -> Person? { people.first { $0.id == id } }

    init(
        _ notes: [FantasyNote.Season],
        people known: [FantasyNames.Candidate] = [],
        years: Set<Int> = [],
        choices: [NameKey: Choice] = [:]
    ) {
        var book = Book(people: known.map { Person(id: $0.id, name: $0.name, aliases: $0.aliases, isNew: false) }, choices: choices)
        var seen: Set<Int> = []
        var seasons: [Season] = []
        // Oldest first, so a surname added one year joins the person already
        // there without one.
        for (index, note) in notes.enumerated().sorted(by: { ($0.element.year, $0.offset) < ($1.element.year, $1.offset) }) {
            seasons.append(book.read(note, index: index, isInApp: years.contains(note.year), isRepeat: !seen.insert(note.year).inserted))
        }
        // Built at the end: a later year can be what gives somebody a surname.
        let names = Dictionary(book.people.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        self.seasons = seasons.map { $0.named(names) }.reversed()
        people = book.people.sorted { SeasonLedger.isNamed($0.name, $0.id, before: $1.name, $1.id) }
        links = book.links
    }

    // MARK: - Working out who's who

    private struct Book {
        var people: [Person]
        let choices: [NameKey: Choice]
        var links: [Link] = []

        mutating func read(_ note: FantasyNote.Season, index: Int, isInApp: Bool, isRepeat: Bool) -> Season {
            let written = unique(note.members.map(\.name))
            var found = resolve(members: written, in: note.year)
            let memberIDs = Set(found.values)

            for name in unique(note.rows.flatMap(\.winners)) where found[FantasyNames.key(name)] == nil {
                found[FantasyNames.key(name)] = resolve(winner: name, in: note.year, members: memberIDs, written: written, found: found)
            }

            var paid: [String: Bool] = [:]
            var order: [String] = []
            for member in note.members {
                guard let id = found[FantasyNames.key(member.name)] else { continue }
                if paid[id] == nil { order.append(id) }
                paid[id] = (paid[id] ?? false) || member.isPaid
            }
            var wins: [Win] = []
            for row in note.rows {
                for name in row.winners {
                    guard let id = found[FantasyNames.key(name)], !wins.contains(where: { $0.slot == row.slot && $0.personID == id }) else { continue }
                    wins.append(Win(slot: row.slot, personID: id, isPaid: row.isPaid))
                }
            }
            var spellings: [String: Set<String>] = [:]
            for name in written + note.rows.flatMap(\.winners) {
                if let id = found[FantasyNames.key(name)] { spellings[id, default: []].insert(name) }
            }
            var notices: [String] = []
            if isRepeat { notices.append("\(String(note.year)) is in the note more than once.") }
            if order.count < written.count { notices.append("Two of its members are down as the same person.") }
            return Season(
                id: index, note: note, isInApp: isInApp, isRepeat: isRepeat,
                members: order.map { Member(personID: $0, isPaid: paid[$0] ?? false) },
                wins: wins, spellings: spellings,
                ledger: SeasonLedger(year: note.year, members: []), notices: notices
            )
        }

        /// Exact and known spellings for everyone first, then the starts of
        /// names, among people this season doesn't have yet.
        private mutating func resolve(members written: [String], in year: Int) -> [String: String] {
            var found: [String: String] = [:]
            for name in written {
                guard let choice = choices[NameKey(year: year, written: name)] else { continue }
                let id = take(choice, for: name)
                found[FantasyNames.key(name)] = id
                // Still listed, or there would be no changing it back.
                link(name, id, .prefix, year)
            }
            // Exact ones before other spellings: read in one go, a short form
            // took the person whose full name was further down the list.
            for wanted in [FantasyNames.Match.exact, .alias] {
                for name in written where found[FantasyNames.key(name)] == nil {
                    guard let match = FantasyNames.find(name, among: people.map(\.candidate)), match.match == wanted,
                          !found.values.contains(match.id) else { continue }
                    found[FantasyNames.key(name)] = match.id
                    if wanted == .alias { link(name, match.id, .alias, year) }
                }
            }
            let waiting = written.filter { found[FantasyNames.key($0)] == nil }
            let free = people.filter { !found.values.contains($0.id) }.map(\.candidate)
            let close = waiting.map { FantasyNames.find($0, among: free) }
            for (name, match) in zip(waiting, close) {
                let key = FantasyNames.key(name)
                // Two members can't both be the one person.
                if let match, close.count(where: { $0?.id == match.id }) == 1 {
                    found[key] = match.id
                    learn(name, for: match.id)
                    link(name, match.id, .prefix, year)
                } else {
                    found[key] = add(name, in: year)
                }
            }
            return found
        }

        private mutating func resolve(winner name: String, in year: Int, members: Set<String>, written: [String], found: [String: String]) -> String {
            if let choice = choices[NameKey(year: year, written: name)] {
                let id = take(choice, for: name)
                link(name, id, .prefix, year, isMissing: !members.contains(id))
                return id
            }
            // As this season writes its members, as well as by their names.
            let playing = people.filter { members.contains($0.id) }.map { person in
                var candidate = person.candidate
                candidate.aliases += written.filter { found[FantasyNames.key($0)] == person.id }
                return candidate
            }
            if let match = FantasyNames.find(name, among: playing) {
                if match.match == .prefix { learn(name, for: match.id) }
                if match.match != .exact { link(name, match.id, match.match, year) }
                return match.id
            }
            if let match = FantasyNames.find(name, among: people.map(\.candidate)) {
                if match.match == .prefix { learn(name, for: match.id) }
                link(name, match.id, match.match, year, isMissing: true)
                return match.id
            }
            let id = add(name, in: year)
            link(name, id, .none, year, isMissing: true)
            return id
        }

        private mutating func take(_ choice: Choice, for name: String) -> String {
            switch choice {
            case .person(let id, let chosen):
                // Somebody the note only gets to in a later year.
                if !people.contains(where: { $0.id == id }) { people.append(Person(id: id, name: chosen, aliases: [], isNew: true)) }
                return id
            case .someoneNew:
                // The same new person in every year the name was changed for.
                let id = "new:\(FantasyNames.key(name))#picked"
                if !people.contains(where: { $0.id == id }) { people.append(Person(id: id, name: name, aliases: [], isNew: true)) }
                return id
            }
        }

        private mutating func add(_ name: String, in year: Int) -> String {
            var id = "new:\(FantasyNames.key(name))"
            if people.contains(where: { $0.id == id }) { id += "|\(year)" }
            if !people.contains(where: { $0.id == id }) { people.append(Person(id: id, name: name, aliases: [], isNew: true)) }
            return id
        }

        /// The longer way of writing it is the name to keep, except for
        /// somebody in the app already, who's called what they're called.
        private mutating func learn(_ written: String, for id: String) {
            guard let index = people.firstIndex(where: { $0.id == id }) else { return }
            let (old, new) = (FantasyNames.key(people[index].name), FantasyNames.key(written))
            if people[index].isNew, new.count > old.count, new.hasPrefix(old) {
                people[index].aliases.append(people[index].name)
                people[index].name = written
            } else {
                people[index].aliases.append(written)
            }
        }

        private mutating func link(_ written: String, _ id: String, _ match: FantasyNames.Match, _ year: Int, isMissing: Bool = false) {
            let link = Link(written: written, personID: id, match: match, isMissingFromMembers: isMissing, years: [year])
            if let index = links.firstIndex(where: { $0.id == link.id }) {
                if !links[index].years.contains(year) { links[index].years.append(year) }
            } else {
                links.append(link)
            }
        }

        private func unique(_ names: [String]) -> [String] {
            var seen: Set<String> = []
            return names.filter { seen.insert(FantasyNames.key($0)).inserted }
        }
    }
}

private extension FantasyImportPlan.Season {
    /// With everyone's name settled: its ledger, and what the hand-written
    /// totals disagree with.
    func named(_ names: [String: String]) -> Self {
        let ledger = SeasonLedger(
            id: "\(id)",
            year: note.year,
            buyIn: note.buyIn,
            weeklyPrize: note.weeklyPrize,
            runnerUpPrize: note.runnerUpPrize,
            weekCount: note.weekCount,
            draftDate: note.draftDate,
            draftOrderNote: note.draftOrderNote,
            leagueLink: note.leagueLink,
            notes: note.notes,
            members: members.map { .init(id: $0.personID, name: names[$0.personID] ?? "", paidAt: $0.isPaid ? .distantPast : nil) },
            wins: wins.map { .init(slot: $0.slot, personID: $0.personID, name: names[$0.personID] ?? "", paidOutAt: $0.isPaid ? .distantPast : nil) }
        )
        return Self(
            id: id, note: note, isInApp: isInApp, isRepeat: isRepeat, members: members, wins: wins, spellings: spellings, ledger: ledger,
            notices: notices
                + note.unsure.map { "\"\($0)\" has a question mark. The amount was read as it's written." }
                + (note.droppedPassword ? ["A line with a password in it is left out."] : [])
                + (ledger.moneyNote.map { [$0] } ?? [])
                + Self.disagreements(note.totals, ledger)
        )
    }

    /// The table is what gets saved. A total added up by hand that says
    /// otherwise means one of the two has a slip in it.
    static func disagreements(_ totals: [FantasyNote.Total], _ ledger: SeasonLedger) -> [String] {
        guard ledger.hasKnownMoney else { return [] }
        return [FantasySlot.Kind.week, .runnerUp, .champion].flatMap { kind -> [String] in
            let written = totals.filter { $0.kind == kind }
            guard !written.isEmpty else { return [] }
            let people = SeasonLedger.byPerson(ledger.awards.filter { $0.slot.kind == kind })
                .sorted { SeasonLedger.isNamed($0.name, $0.id, before: $1.name, $1.id) }
            var unmentioned = people
            var notices: [String] = []
            for total in written {
                let place = kind == .week ? "for weekly wins" : kind == .champion ? "for the championship" : "for second place"
                let candidates = people.map { FantasyNames.Candidate(id: $0.id, name: $0.name) }
                let person = FantasyNames.find(total.name, among: candidates).flatMap { match in people.first { $0.id == match.id } }
                unmentioned.removeAll { $0.id == person?.id }
                if (person?.total ?? 0) != total.cents {
                    notices.append("The note adds up \(FantasyMoney.text(total.cents)) \(place) for \(total.name). The table gives \(FantasyMoney.text(person?.total ?? 0)).")
                }
            }
            return notices + unmentioned.filter { $0.total > 0 }.map {
                "The note's totals leave out \($0.name). The table gives them \(FantasyMoney.text($0.total))."
            }
        }
    }
}
