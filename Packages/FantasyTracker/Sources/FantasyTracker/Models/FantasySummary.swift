import Core
import Foundation

extension SeasonLedger {
    /// The message that goes to everyone at the end of the year: what each
    /// person won week by week, and what the champion takes. nil while there's
    /// nothing to tell.
    func summary(leagueName: String = SharedFantasyLeague.defaultName) -> String? {
        guard !awards.isEmpty else { return nil }
        var blocks = ["\(leagueName) \(String(year))"]

        let weekly = Self.byPerson(awards.filter { $0.slot.week != nil }).sorted {
            ($0.total, $0.awards.count) == ($1.total, $1.awards.count)
                ? Self.isNamed($0.name, $0.id, before: $1.name, $1.id)
                : ($0.total, $0.awards.count) > ($1.total, $1.awards.count)
        }
        if !weekly.isEmpty {
            blocks.append((["Weekly winners:"] + weekly.map { person in
                "\(person.name) - \(person.hasUnknown ? counted(person.awards.count, "win") : FantasyMoney.text(person.total))"
            }).joined(separator: "\n"))
        }
        if !runnersUp.isEmpty { blocks.append(Self.block("Runner-up:", runnersUp)) }
        blocks.append(champions.isEmpty ? "Championship:\nStill to be decided" : Self.block("Championship:", champions))
        return blocks.joined(separator: "\n\n")
    }

    private static func block(_ title: String, _ awards: [Award]) -> String {
        ([title] + awards.map { award in
            guard let amount = award.amount, amount > 0 else { return award.name }
            return "\(award.name) - \(FantasyMoney.text(amount))"
        }).joined(separator: "\n")
    }
}
