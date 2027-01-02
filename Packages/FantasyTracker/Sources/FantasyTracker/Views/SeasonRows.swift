import Core
import SwiftUI

/// Pot, weekly prize and what the champion takes, side by side, or one under
/// another when the type is too large for that.
struct SeasonFigures: View {
    let ledger: SeasonLedger

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 12) {
                figures.frame(maxWidth: .infinity, alignment: .leading)
            }
            VStack(alignment: .leading, spacing: 12) { figures }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var figures: some View {
        figure("Pot", ledger.pot, detail: Self.potDetail(ledger))
        figure("Weekly prize", ledger.weeklyPrize, detail: counted(ledger.weekCount, "week"))
        figure("Champion gets", ledger.prize(for: .champion), detail: Self.championDetail(ledger))
    }

    private func figure(_ title: String, _ cents: Int?, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(cents.map { FantasyMoney.text($0) } ?? "–")
                .font(.title2)
                .fontWeight(.semibold)
                .monospacedDigit()
                .foregroundStyle(cents == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                .accessibilityLabel(cents.map { FantasyMoney.text($0) } ?? "Not known")
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityElement(children: .combine)
    }

    static func potDetail(_ ledger: SeasonLedger) -> String {
        ledger.buyIn.map { "\(ledger.members.count) × \(FantasyMoney.text($0))" } ?? counted(ledger.members.count, "member")
    }

    static func championDetail(_ ledger: SeasonLedger) -> String {
        if !ledger.champions.isEmpty { return ledger.champions.map(\.name).formatted(.list(type: .and)) }
        if let prize = ledger.runnerUpPrize, prize > 0 { return "Runner-up \(FantasyMoney.text(prize))" }
        return "Not decided"
    }
}

struct MoneyNote: View {
    let text: String

    var body: some View {
        // Not a Label: inside the import list's switches one put its symbol on a
        // line of its own, above the words.
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Image(systemName: "exclamationmark.circle").accessibilityHidden(true)
            Text(text)
        }
        .foregroundStyle(.moduleWarning)
    }
}

// MARK: - Buy-ins

struct BuyInHeader: View {
    let ledger: SeasonLedger

    var body: some View {
        HStack {
            Text("Buy-ins")
            Spacer()
            if !ledger.members.isEmpty {
                Text("\(ledger.paidCount) of \(ledger.members.count) paid")
                    .headerDetail()
                    .monospacedDigit()
            }
        }
    }
}

/// Everyone in the season, each a tick. Two or three across, so ten people
/// don't push the winners off the screen.
struct BuyInGrid: View {
    let parts: SeasonParts
    @ScaledMetric private var columnWidth = 130
    @Environment(\.moduleLayout) private var layout

    var body: some View {
        let ledger = parts.ledger
        if ledger.members.isEmpty {
            HStack {
                Text("Nobody's in yet")
                    .foregroundStyle(.secondary)
                Spacer()
                if parts.isEditable {
                    Button("Add Members") { parts.act(.edit) }
                        .buttonStyle(.borderless)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: columnWidth), spacing: 12)], alignment: .leading, spacing: 4) {
                    ForEach(ledger.members) { member in
                        if parts.isEditable {
                            Button { parts.act(.toggleBuyIn(member)) } label: { label(member) }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(.isToggle)
                        } else {
                            label(member)
                        }
                    }
                }
                Text(owes(ledger))
                    .font(.footnote)
                    .foregroundStyle(ledger.unpaid.isEmpty ? AnyShapeStyle(.secondary) : AnyShapeStyle(.moduleWarning))
            }
        }
    }

    private func label(_ member: SeasonLedger.Member) -> some View {
        HStack(spacing: 8) {
            Tick(isOn: member.isPaid)
            Text(member.name)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .frame(minHeight: layout.tapHeight(mac: 36))
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(member.name)
        .accessibilityValue(member.isPaid ? "Buy-in paid" : "Buy-in not paid")
    }

    private func owes(_ ledger: SeasonLedger) -> String {
        guard !ledger.unpaid.isEmpty else { return "Everyone's paid in." }
        let names = ledger.unpaid.map(\.name).formatted(.list(type: .and))
        let each = ledger.buyIn.map { " \(FantasyMoney.text($0))\(ledger.unpaid.count > 1 ? " each" : "")" } ?? ""
        return "\(names) still \(ledger.unpaid.count == 1 ? "owes" : "owe")\(each.isEmpty ? " their buy-in" : each)."
    }
}

struct Tick: View {
    let isOn: Bool

    @Environment(\.moduleLayout) private var layout
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 22

    var body: some View {
        if layout == .sidebar {
            Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(isOn ? AnyShapeStyle(.moduleAccent) : AnyShapeStyle(.tertiary))
        } else {
            LookCheckMark(isDone: isOn).frame(width: size, height: size)
        }
    }
}

// MARK: - Winners

struct WinnersHeader: View {
    let title: String

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Text("Paid out")
                .headerDetail()
                .accessibilityHidden(true)
        }
    }
}

/// A week, second place or the championship: who won it, what they get and
/// whether they've had it. A tie has a line for each winner.
struct SlotRow: View {
    let slot: FantasySlot
    let parts: SeasonParts
    @ScaledMetric private var numberWidth = 26
    @Environment(\.moduleLayout) private var layout

    var body: some View {
        let awards = parts.ledger.awards(for: slot)
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            if let week = slot.week {
                Text("\(week)")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: numberWidth, alignment: .leading)
                    .accessibilityHidden(true)
            } else {
                Image(systemName: slot == .champion ? "trophy.fill" : "medal")
                    .foregroundStyle(.moduleMark)
                    .frame(width: numberWidth, alignment: .leading)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                if awards.isEmpty {
                    undecided
                } else {
                    ForEach(awards) { award in
                        HStack(spacing: 8) {
                            winner(award)
                            paidTick(award)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var undecided: some View {
        let isNext = parts.ledger.firstUndecidedWeek.map { slot == .week($0) } ?? (slot.week == nil)
        let title = slot.week == nil ? "Choose \(slot == .champion ? "Champion" : "Runner-up")" : "Choose Winner"
        if parts.isEditable {
            Button { parts.act(.pick(slot)) } label: {
                Text(title)
                    .foregroundStyle(isNext ? AnyShapeStyle(.moduleAccent) : AnyShapeStyle(.tertiary))
                    .frame(maxWidth: .infinity, minHeight: layout.tapHeight(mac: 32), alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(slot.title), \(title)")
        } else {
            Text("Not decided")
                .foregroundStyle(.secondary)
                .frame(minHeight: layout.tapHeight(mac: 32))
                .accessibilityLabel("\(slot.title), not decided")
        }
    }

    @ViewBuilder
    private func winner(_ award: SeasonLedger.Award) -> some View {
        let label = HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(award.name)
                    .fontWeight(slot.week == nil ? .semibold : .regular)
                if slot.week == nil {
                    Text(slot.title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            if let amount = award.amount, amount > 0 {
                Text(FantasyMoney.text(amount))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .frame(minHeight: layout.tapHeight(mac: 32))
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(slot.title), \(award.name)")
        .accessibilityValue(award.amount.map { FantasyMoney.text($0) } ?? "")

        if parts.isEditable {
            Button { parts.act(.pick(slot)) } label: { label }
                .buttonStyle(.plain)
                .accessibilityHint("Changes the winner")
                .contextMenu {
                    Button("Change Winner", systemImage: "person.crop.circle") { parts.act(.pick(slot)) }
                    Button("Change Amount…", systemImage: "dollarsign.circle") { parts.act(.changeAmount(award)) }
                    Button("Use the Usual Prize", systemImage: "arrow.uturn.backward") { parts.act(.usualAmount(award)) }
                }
        } else {
            label
        }
    }

    @ViewBuilder
    private func paidTick(_ award: SeasonLedger.Award) -> some View {
        if award.hasPrize {
            if parts.isEditable {
                Button { parts.act(.togglePaidOut(award)) } label: {
                    Tick(isOn: award.isPaid)
                        .frame(minWidth: 40, minHeight: layout.tapHeight(mac: 32), alignment: .trailing)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Paid out to \(award.name)")
                .accessibilityValue(award.isPaid ? "Yes" : "No")
                .accessibilityAddTraits(.isToggle)
            } else {
                Tick(isOn: award.isPaid)
                    .frame(minWidth: 40, alignment: .trailing)
                    .accessibilityLabel(award.isPaid ? "Paid out" : "Not paid out")
            }
        }
    }
}

struct OwedRow: View {
    let owed: SeasonLedger.Owed
    let parts: SeasonParts
    @Environment(\.moduleLayout) private var layout

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                who
                Spacer(minLength: 8)
                amount
                markPaid
            }
            VStack(alignment: .leading, spacing: 6) {
                who
                amount
                markPaid
            }
        }
        .padding(.vertical, 2)
    }

    private var who: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(owed.name)
                .fontWeight(.semibold)
            Text(owed.reasons)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var amount: some View {
        Text(owed.amountText)
            .fontWeight(.semibold)
            .monospacedDigit()
    }

    @ViewBuilder
    private var markPaid: some View {
        if parts.isEditable {
            Button(layout == .sidebar ? "Mark All Paid" : "Mark Paid") { parts.act(.markAllPaid(owed)) }
                .moduleSecondaryAction()
                .controlSize(layout == .sidebar ? .small : .regular)
                .accessibilityLabel("Mark all paid to \(owed.name)")
        }
    }
}

// MARK: - The draft

struct DraftDetails: View {
    let ledger: SeasonLedger

    static func hasAny(_ ledger: SeasonLedger) -> Bool {
        ledger.draftDate != nil || !ledger.draftOrderNote.isEmpty || !ledger.draftOrder.isEmpty || !ledger.leagueLink.isEmpty
    }

    var body: some View {
        if let date = ledger.draftDate {
            LabeledContent("Date", value: date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute()))
        }
        if !ledger.draftOrder.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Order")
                Text(ledger.draftOrder.map { "\($0.draftPosition ?? 0). \($0.name)" }.joined(separator: "\n"))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .accessibilityElement(children: .combine)
        }
        if !ledger.draftOrderNote.isEmpty {
            Text(ledger.draftOrderNote)
                .foregroundStyle(.secondary)
        }
        if let url = FantasyLink.url(ledger.leagueLink) {
            Link(destination: url) {
                Label("Open League", systemImage: "arrow.up.right.square")
            }
            .help(url.absoluteString)
        } else if !ledger.leagueLink.isEmpty {
            LabeledContent("League", value: ledger.leagueLink)
        }
    }
}
