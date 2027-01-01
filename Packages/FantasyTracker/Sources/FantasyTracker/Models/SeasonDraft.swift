import Foundation

/// A season being started or edited. Nothing reaches the store until Save.
struct SeasonDraft: Equatable {
    struct Member: Identifiable, Equatable {
        /// The person's, or made up for somebody who isn't saved yet.
        let id: String
        var name: String
        var position: Int?
        var isNew = false
    }

    var year: Int
    /// As typed. Blank is "not known", never $0.
    var buyIn = ""
    var weeklyPrize = ""
    var runnerUpPrize = ""
    var weekCount = SharedFantasySeason.defaultWeekCount
    var hasDraft = false
    var draftDate: Date
    var orderNote = ""
    var link = ""
    var notes = ""
    var members: [Member] = []

    static let years = 1980...2100
    static let weekCounts = 1...22

    /// Last season again: the same people and amounts, nothing paid, and no
    /// draft, which is a different day every year.
    static func new(after last: SeasonLedger?, asOf now: Date = .now, calendar: Calendar = .current, locale: Locale = .current) -> SeasonDraft {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        var draft = SeasonDraft(year: last.map { $0.year + 1 } ?? gregorian.component(.year, from: now), draftDate: now)
        guard let last else { return draft }
        draft.buyIn = FantasyMoney.editable(last.buyIn, locale: locale)
        draft.weeklyPrize = FantasyMoney.editable(last.weeklyPrize, locale: locale)
        draft.runnerUpPrize = FantasyMoney.editable(last.runnerUpPrize, locale: locale)
        draft.weekCount = last.weekCount
        draft.link = last.leagueLink
        draft.members = last.members.map { Member(id: $0.id, name: $0.name) }
        return draft
    }

    static func editing(_ season: SeasonLedger, asOf now: Date = .now, locale: Locale = .current) -> SeasonDraft {
        SeasonDraft(
            year: season.year,
            buyIn: FantasyMoney.editable(season.buyIn, locale: locale),
            weeklyPrize: FantasyMoney.editable(season.weeklyPrize, locale: locale),
            runnerUpPrize: FantasyMoney.editable(season.runnerUpPrize, locale: locale),
            weekCount: season.weekCount,
            hasDraft: season.draftDate != nil,
            draftDate: season.draftDate ?? now,
            orderNote: season.draftOrderNote,
            link: season.leagueLink,
            notes: season.notes,
            members: season.members.map { Member(id: $0.id, name: $0.name, position: $0.draftPosition) }
        )
    }

    // MARK: - Members

    static func name(_ text: String) -> String? {
        let trimmed = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Adds somebody by name: the one there already is, if there is one, so
    /// typing a name twice doesn't make two people.
    mutating func add(_ typed: String, among people: [(id: String, name: String)]) {
        guard let name = Self.name(typed) else { return }
        let key = FantasyNames.key(name)
        guard !members.contains(where: { FantasyNames.key($0.name) == key }) else { return }
        if let known = people.first(where: { FantasyNames.key($0.name) == key }) {
            members.append(Member(id: known.id, name: known.name))
        } else {
            members.append(Member(id: "new:\(key)", name: name, isNew: true))
        }
    }

    /// Takes one out, and closes the gap they leave in the draft order.
    mutating func remove(_ id: String) {
        guard let index = members.firstIndex(where: { $0.id == id }) else { return }
        let position = members.remove(at: index).position
        guard let position else { return }
        for index in members.indices {
            if let other = members[index].position, other > position { members[index].position = other - 1 }
        }
    }

    /// Whoever had that position gets this person's old one.
    mutating func setPosition(_ position: Int?, for id: String) {
        guard let index = members.firstIndex(where: { $0.id == id }) else { return }
        if let position, let other = members.firstIndex(where: { $0.position == position && $0.id != id }) {
            members[other].position = members[index].position
        }
        members[index].position = position
    }

    // MARK: - Checks

    enum Problem: Equatable {
        case yearTaken(Int)
        case unreadableAmount(String)

        var message: String {
            switch self {
            case .yearTaken(let year): "There's already a \(String(year)) season."
            case .unreadableAmount(let text): "\"\(text)\" isn't an amount."
            }
        }
    }

    /// `takenYears` leaves out the season being edited.
    func problem(takenYears: Set<Int>, locale: Locale = .current) -> Problem? {
        if takenYears.contains(year) { return .yearTaken(year) }
        for amount in [buyIn, weeklyPrize, runnerUpPrize] where Self.name(amount) != nil {
            if FantasyMoney.parse(amount, locale: locale) == nil { return .unreadableAmount(amount) }
        }
        return nil
    }

    /// The season as it would be, for showing what the champion would get.
    func preview(locale: Locale = .current) -> SeasonLedger {
        SeasonLedger(
            year: year,
            buyIn: FantasyMoney.parse(buyIn, locale: locale),
            weeklyPrize: FantasyMoney.parse(weeklyPrize, locale: locale),
            runnerUpPrize: FantasyMoney.parse(runnerUpPrize, locale: locale),
            weekCount: weekCount,
            members: members.map { .init(id: $0.id, name: $0.name) }
        )
    }
}

enum FantasyLink {
    /// A web address from what was typed, with or without "https://". nil for
    /// anything else.
    static func url(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(where: \.isWhitespace) else { return nil }
        let full = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard let url = URL(string: full), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host(), host.contains(".") else { return nil }
        return url
    }
}
