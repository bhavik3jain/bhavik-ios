import Core
import Foundation

/// What a season's page leads with on the phone: the champion once there is
/// one, what happens next until then, and who's won the most weeks.
struct SeasonLead: Equatable {
    var eyebrow: String
    /// "$60 to pay out", or nothing.
    var aside = ""
    var title: String
    var figure = ""
    let leaders: [HomeTile.Leader]

    init(_ ledger: SeasonLedger, asOf now: Date = .now) {
        let owed = ledger.owed.reduce(0) { $0 + $1.total }
        aside = owed > 0 ? "\(FantasyMoney.text(owed)) to pay out" : ""
        leaders = FantasyTile.rows(FantasyGlance([ledger], asOf: now))
        if ledger.champions.isEmpty {
            let status = ledger.statusText(asOf: now)
            eyebrow = "Next"
            title = status.prefix(1).uppercased() + status.dropFirst()
        } else {
            eyebrow = ledger.champions.count > 1 ? "Champions" : "Champion"
            title = ledger.champions.map(\.name).formatted(.list(type: .and))
            figure = ledger.prize(for: .champion).flatMap { $0 > 0 ? FantasyMoney.text($0) : nil } ?? ""
        }
    }
}
