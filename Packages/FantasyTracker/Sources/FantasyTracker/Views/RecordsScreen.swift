import Core
import CoreData
import SwiftUI

/// Everyone's all-time figures, and the league's records.
struct RecordsScreen: View {
    @Environment(\.moduleLayout) private var layout

    private var fetch = FantasyFetch()
    @AppStorage("fantasy.recordSort") private var sortRaw = FantasyRecordSort.titles.rawValue
    @State private var opened: String?

    private var sort: FantasyRecordSort { FantasyRecordSort(rawValue: sortRaw) ?? .titles }

    var body: some View {
        let records = fetch.records
        NavigationStack {
            Group {
                if records.people.isEmpty {
                    ContentUnavailableView {
                        Label("No records", systemImage: "trophy")
                    } description: {
                        Text("Titles, weekly wins and winnings add up here, season by season.")
                    }
                    .scrollsForRefresh()
                } else if layout == .sidebar {
                    MacRecords(records: records) { opened = $0 }
                } else {
                    phoneList(records)
                }
            }
            .refreshesFromCloud()
            .navigationTitle("Records")
            .navigationDestination(item: $opened) { PersonView(personID: $0) }
            .debugOpensFirstItem { opened = records.sorted(by: .titles).first?.id }
        }
    }

    private func phoneList(_ records: FantasyRecords) -> some View {
        List {
            Section {
                Picker("Sort by", selection: $sortRaw) {
                    ForEach(FantasyRecordSort.allCases) { Text($0.title).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            Section {
                ForEach(records.sorted(by: sort)) { person in
                    NavigationLink {
                        PersonView(personID: person.id)
                    } label: {
                        PersonRow(person: person, sort: sort)
                    }
                }
            } footer: {
                if let note = records.moneyNote { Text(note) }
            }
            let league = LeagueRecord.all(records)
            if !league.isEmpty {
                Section("League records") {
                    ForEach(league) { record in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(record.title)
                                Spacer(minLength: 8)
                                Text(record.value)
                                    .fontWeight(.semibold)
                                    .monospacedDigit()
                            }
                            Text(record.holders)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }
}

/// One of the league's records, in words.
struct LeagueRecord: Identifiable, Equatable {
    let title: String
    let value: String
    let holders: String
    let symbol: String

    var id: String { title }

    static func all(_ records: FantasyRecords) -> [LeagueRecord] {
        [
            make("Most weekly wins in a season", records.mostWeeklyWinsInASeason, symbol: "calendar.circle.fill"),
            make("Most titles", records.mostTitles, symbol: "trophy.circle.fill"),
            make("Longest winning run", records.longestStreak, unit: "week", symbol: "flame.circle.fill"),
        ].compactMap(\.self)
    }

    private static func make(_ title: String, _ record: FantasyRecords.Record?, unit: String? = nil, symbol: String) -> LeagueRecord? {
        guard let record else { return nil }
        // An early season can have everyone level on one win.
        let shown = record.holders.prefix(3)
        let more = record.holders.count - shown.count
        return LeagueRecord(
            title: title,
            value: unit.map { counted(record.count, $0) } ?? record.count.formatted(),
            holders: shown.joined(separator: " · ") + (more > 0 ? " and \(more) more" : ""),
            symbol: symbol
        )
    }
}

private struct PersonRow: View {
    let person: FantasyRecords.Person
    let sort: FantasyRecordSort

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(person.name)
                    .fontWeight(.semibold)
                Text(person.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text(value)
                .fontWeight(.semibold)
                .monospacedDigit()
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private var value: String {
        switch sort {
        case .titles: person.titles.formatted()
        case .weeklyWins: person.weeklyWins.formatted()
        case .net: person.net.map { FantasyMoney.signed($0) } ?? "–"
        }
    }
}

/// The Mac's: every column at once, each one sortable.
private struct MacRecords: View {
    let records: FantasyRecords
    let open: (String) -> Void

    @State private var sortOrder = [
        KeyPathComparator(\FantasyRecords.Person.titles, order: .reverse),
        KeyPathComparator(\FantasyRecords.Person.weeklyWins, order: .reverse),
    ]
    @State private var selection: FantasyRecords.Person.ID?

    var body: some View {
        let league = LeagueRecord.all(records)
        VStack(alignment: .leading, spacing: 16) {
            if !league.isEmpty {
                HStack(spacing: 14) {
                    ForEach(league) { record in
                        MacStatCard(title: record.title, value: record.value, detail: record.holders, symbol: record.symbol, tint: FantasyTrackerModule.accent.color)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)
            }
            Table(records.people.sorted(using: sortOrder), selection: $selection, sortOrder: $sortOrder) {
                TableColumn("Name", value: \.name)
                    .width(min: 120, ideal: 180)
                number("Titles", \.titles)
                number("Runner-up", \.runnerUps)
                number("Weekly wins", \.weeklyWins)
                number("Seasons", \.seasons)
                money("Won", \.winnings)
                money("Buy-ins", \.buyIns)
                TableColumn("Net", value: \.netSortKey) { person in
                    Text(person.net.map { FantasyMoney.signed($0) } ?? "–").monospacedDigit()
                }
                .width(min: 70, ideal: 90)
                .alignment(.numeric)
            }
            .tableRowBackgroundsPlain()
            .contextMenu(forSelectionType: FantasyRecords.Person.ID.self) { _ in
            } primaryAction: { ids in
                if let id = ids.first { open(id) }
            }
            if let note = records.moneyNote {
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 12)
            }
        }
    }

    private typealias Column = TableColumnContent<FantasyRecords.Person, KeyPathComparator<FantasyRecords.Person>>

    private func number(_ title: LocalizedStringKey, _ key: KeyPath<FantasyRecords.Person, Int> & Sendable) -> some Column {
        TableColumn(title, value: key) { Text($0[keyPath: key].formatted()).monospacedDigit() }
            .width(min: 60, ideal: 80)
            .alignment(.numeric)
    }

    private func money(_ title: LocalizedStringKey, _ key: KeyPath<FantasyRecords.Person, Int> & Sendable) -> some Column {
        TableColumn(title, value: key) { person in
            Text(person.net == nil ? "–" : FantasyMoney.text(person[keyPath: key])).monospacedDigit()
        }
        .width(min: 70, ideal: 90)
        .alignment(.numeric)
    }
}
