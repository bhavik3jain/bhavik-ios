import Foundation

/// Fantasy from outside the module: the home row's line, the long-press peek,
/// and the Mac Overview's card. It's always about the latest season.
struct FantasyGlance: Equatable {
    let season: SeasonLedger?
    let now: Date

    init(_ seasons: [SeasonLedger], asOf now: Date = .now) {
        season = seasons.max { $0.year < $1.year }
        self.now = now
    }

    /// "2026 · Week 9 winner needed".
    var homeDetail: String {
        guard let season else { return "Add your league" }
        return "\(String(season.year)) · \(season.statusText(asOf: now))"
    }

    struct Leader: Identifiable, Equatable {
        let id: String
        let name: String
        let wins: Int
    }

    /// Who's won the most weeks.
    var leaders: [Leader] {
        guard let season else { return [] }
        return SeasonLedger.byPerson(season.awards.filter { $0.slot.week != nil })
            .map { Leader(id: $0.id, name: $0.name, wins: $0.awards.count) }
            .sorted { $0.wins == $1.wins ? SeasonLedger.isNamed($0.name, $0.id, before: $1.name, $1.id) : $0.wins > $1.wins }
    }
}
