import Core
import CoreData
import SwiftUI

/// One season: the money, who's paid in, who won what and who's still owed.
/// The Season tab and Past Seasons both show this.
struct SeasonPage<Actions: View>: View {
    let season: SharedFantasySeason
    let leagues: [SharedFantasyLeague]
    /// More for the menu than a season's own.
    @ViewBuilder let actions: Actions

    @Environment(\.managedObjectContext) private var context
    @Environment(\.fantasyPersistentContainer) private var container
    @Environment(\.moduleLayout) private var layout

    /// Keeps this in step with the season's members and results.
    private var fetch = FantasyFetch()
    @State private var picking: PickedSlot?
    @State private var isEditing = false
    @State private var changing: SeasonLedger.Award?
    @State private var amount = ""

    init(season: SharedFantasySeason, leagues: [SharedFantasyLeague], @ViewBuilder actions: () -> Actions) {
        self.season = season
        self.leagues = leagues
        self.actions = actions()
    }

    private var desk: FantasyDesk { FantasyDesk(context: context, container: container) }

    var body: some View {
        // Asked for so that ticking something redraws this.
        let isHere = fetch.seasons.contains(season)
        if season.isGone || !isHere {
            ContentUnavailableView("Season Deleted", systemImage: "football")
        } else {
            page(SeasonLedger(season), isEditable: desk.isEditable(season))
        }
    }

    private func page(_ ledger: SeasonLedger, isEditable: Bool) -> some View {
        let parts = SeasonParts(ledger: ledger, isEditable: isEditable, act: act)
        return Group {
            if layout == .sidebar {
                MacSeason(parts: parts, leagues: leagues)
            } else {
                PhoneSeason(parts: parts, leagues: leagues)
            }
        }
        .navigationTitle("\(String(ledger.year)) Season")
        .navigationBarTitleDisplayMode(.inline)
        .moduleSubtitle(ledger.statusText())
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    if let summary = ledger.summary(leagueName: leagueName) {
                        ShareLink(item: summary) { Label("Share Summary", systemImage: "square.and.arrow.up") }
                    }
                    if isEditable {
                        Button("Edit Season", systemImage: "pencil") { isEditing = true }
                    }
                    actions
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                }
                .help("More")
            }
        }
        .sheet(item: $picking) { picked in
            WinnerPicker(season: season, slot: picked.slot)
        }
        .sheet(isPresented: $isEditing) {
            SeasonEditorView(season: season, last: nil)
        }
        .textPrompt(
            changing.map { "\($0.name)'s Prize" } ?? "Prize",
            isPresented: Binding { changing != nil } set: { if !$0 { changing = nil } },
            text: $amount,
            prompt: "Amount",
            actionTitle: "Save"
        ) { [changing] in
            if let changing, let cents = FantasyMoney.parse(amount) { desk.setAmount(cents, for: changing, in: season) }
        }
    }

    private var leagueName: String {
        guard let league = season.league, !league.isGone else { return SharedFantasyLeague.defaultName }
        return SeasonDraft.name(league.name) ?? SharedFantasyLeague.defaultName
    }

    private func act(_ action: SeasonAction) {
        withAnimation {
            switch action {
            case .pick(let slot): picking = PickedSlot(slot: slot)
            case .edit: isEditing = true
            case .toggleBuyIn(let member): desk.toggleBuyIn(of: member.id, in: season)
            case .togglePaidOut(let award): desk.togglePaidOut(award, in: season)
            case .markAllPaid(let owed): desk.markAllPaid(owed, in: season)
            case .changeAmount(let award):
                amount = FantasyMoney.editable(award.amount)
                changing = award
            case .usualAmount(let award): desk.setAmount(nil, for: award, in: season)
            }
        }
    }
}

private struct PickedSlot: Identifiable {
    let slot: FantasySlot
    var id: FantasySlot { slot }
}

/// What a season's rows can ask for.
enum SeasonAction {
    case pick(FantasySlot)
    case edit
    case toggleBuyIn(SeasonLedger.Member)
    case togglePaidOut(SeasonLedger.Award)
    case markAllPaid(SeasonLedger.Owed)
    case changeAmount(SeasonLedger.Award)
    case usualAmount(SeasonLedger.Award)
}

/// What both layouts draw from.
struct SeasonParts {
    let ledger: SeasonLedger
    let isEditable: Bool
    let act: @MainActor (SeasonAction) -> Void
}

// MARK: - The phone

private struct PhoneSeason: View {
    let parts: SeasonParts
    let leagues: [SharedFantasyLeague]

    private var ledger: SeasonLedger { parts.ledger }

    var body: some View {
        List {
            Section {
                SeasonFigures(ledger: ledger)
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(ledger.statusText())
                    if let note = ledger.moneyNote { MoneyNote(text: note) }
                }
            }
            Section { BuyInGrid(parts: parts) } header: { BuyInHeader(ledger: ledger) }
            if !ledger.owed.isEmpty {
                Section("Still to pay out") {
                    ForEach(ledger.owed) { OwedRow(owed: $0, parts: parts) }
                }
            }
            Section {
                ForEach(ledger.weeks, id: \.self) { SlotRow(slot: .week($0), parts: parts) }
            } header: {
                WinnersHeader(title: "Weekly winners")
            }
            Section {
                if ledger.showsRunnerUp { SlotRow(slot: .runnerUp, parts: parts) }
                SlotRow(slot: .champion, parts: parts)
            } header: {
                WinnersHeader(title: "Finals")
            }
            if DraftDetails.hasAny(ledger) {
                Section("Draft") { DraftDetails(ledger: ledger) }
            }
            if !ledger.notes.isEmpty {
                Section("Notes") { Text(ledger.notes).textSelection(.enabled) }
            }
            Section {} footer: { LeagueSharingNote(leagues: leagues) }
        }
    }
}

// MARK: - The Mac

/// Two columns of cards: the winners down one side, the money and the draft
/// down the other, or one above the other in a narrow window.
private struct MacSeason: View {
    let parts: SeasonParts
    let leagues: [SharedFantasyLeague]

    private var ledger: SeasonLedger { parts.ledger }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    MacStatCard(
                        title: "Pot", value: ledger.pot.map { FantasyMoney.text($0) } ?? "Not known",
                        detail: SeasonFigures.potDetail(ledger), symbol: "dollarsign.circle.fill", tint: FantasyTrackerModule.accent.color
                    )
                    MacStatCard(
                        title: "Weekly prize", value: ledger.weeklyPrize.map { FantasyMoney.text($0) } ?? "Not known",
                        detail: counted(ledger.weekCount, "week"), symbol: "calendar.circle.fill", tint: FantasyTrackerModule.accent.color
                    )
                    MacStatCard(
                        title: "Champion gets", value: ledger.prize(for: .champion).map { FantasyMoney.text($0) } ?? "Not known",
                        detail: SeasonFigures.championDetail(ledger), symbol: "trophy.circle.fill", tint: FantasyTrackerModule.accent.color
                    )
                }
                if let note = ledger.moneyNote { MoneyNote(text: note).font(.callout) }
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 14) {
                        VStack(spacing: 14) { winners }.frame(minWidth: 340)
                        VStack(spacing: 14) { rest }.frame(minWidth: 340)
                    }
                    VStack(spacing: 14) {
                        winners
                        rest
                    }
                }
                LeagueSharingNote(leagues: leagues)
            }
            .padding(20)
            .readableWidthInSidebar(1100)
        }
    }

    @ViewBuilder
    private var winners: some View {
        card(header: { WinnersHeader(title: "Weekly winners") }) {
            ForEach(ledger.weeks, id: \.self) { week in
                SlotRow(slot: .week(week), parts: parts)
                if week != ledger.weeks.last { Divider() }
            }
        }
        card(header: { WinnersHeader(title: "Finals") }) {
            if ledger.showsRunnerUp {
                SlotRow(slot: .runnerUp, parts: parts)
                Divider()
            }
            SlotRow(slot: .champion, parts: parts)
        }
    }

    @ViewBuilder
    private var rest: some View {
        card(header: { BuyInHeader(ledger: ledger) }) { BuyInGrid(parts: parts) }
        if !ledger.owed.isEmpty {
            card(header: { Text("Still to pay out") }) {
                ForEach(ledger.owed) { OwedRow(owed: $0, parts: parts) }
            }
        }
        if DraftDetails.hasAny(ledger) {
            card(header: { Text("Draft") }) { DraftDetails(ledger: ledger) }
        }
        if !ledger.notes.isEmpty {
            card(header: { Text("Notes") }) { Text(ledger.notes).textSelection(.enabled) }
        }
    }

    private func card(@ViewBuilder header: () -> some View, @ViewBuilder content: () -> some View) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return VStack(alignment: .leading, spacing: 8) {
            header()
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            content()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: shape)
        .overlay(shape.strokeBorder(.separator.opacity(0.7)))
    }
}
