import Core // Only reached on macOS, where Core stands in for the iOS-only SwiftUI API below.
import CoreData
import SwiftUI

extension FinancePointsKind {
    /// One colour a kind on the Mac: in a single tint, three icons at a glance
    /// were one. The phone keeps colour for what it means, and its icons differ.
    var color: LayoutColor {
        switch self {
        case .creditCard: LayoutColor(phone: Look.ink, mac: .blue)
        case .hotel: LayoutColor(phone: Look.ink, mac: .orange)
        case .airline: LayoutColor(phone: Look.ink, mac: .teal)
        }
    }
}

/// A points account's icon and name, its programme small beneath.
struct PointsNameLabel: View {
    @ObservedObject var account: SharedFinancePointsAccount
    /// A line of the caller's own under the name, in place of the programme.
    var detail: String?

    var body: some View {
        if account.isGone {
            EmptyView()
        } else {
            HStack(spacing: 10) {
                Image(systemName: account.kind.symbolName)
                    .foregroundStyle(account.kind.color)
                    .frame(width: 24)
                    .accessibilityLabel(account.kind.displayName)
                VStack(alignment: .leading, spacing: 1) {
                    Text(account.displayName)
                        .lineLimit(1)
                    let program = account.program.trimmingCharacters(in: .whitespaces)
                    let line = detail ?? (program == account.displayName ? "" : program)
                    if !line.isEmpty {
                        Text(line)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
        }
    }
}

/// "+1,200" in green, "−300" in red, "No change" in grey.
struct PointsChangeText: View {
    let change: Int

    var body: some View {
        Text(FinancePointsFigure.text(forChange: change))
            .monospacedDigit()
            .foregroundStyle(change == 0 ? .moduleQuiet : change > 0 ? .moduleGood : .moduleBad)
    }
}

/// A points field: whole numbers, written as they're typed. Not
/// `AmountTextField`, where an empty field and a zero are the same thing:
/// here an account with no points is an answer ("0"), and an empty field is
/// one nobody has got to. Its focus is the caller's, which applies `.focused`.
struct PointsTextField: View {
    /// nil until a balance has been entered.
    let amount: Int?
    let isFocused: Bool
    let commit: (Int) -> Void
    /// Left empty: takes the entry back, and answers what the field goes back to.
    let clear: () -> Int?
    let endEditing: () -> Void

    @State private var text = ""
    @State private var loaded = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TextField("Balance", text: $text)
            .keyboardType(.numberPad)
            .multilineTextAlignment(.trailing)
            .monospacedDigit()
            .onAppear {
                guard !loaded else { return }
                loaded = true
                text = Self.text(amount)
            }
            .onChange(of: text) { _, newText in
                guard isFocused, let typed = FinancePointsInput.parse(newText), typed != amount else { return }
                commit(typed)
            }
            .onChange(of: isFocused) { _, isFocused in
                guard !isFocused else { return }
                // Only once the reader's done with it: mid-edit an empty
                // field is a new figure about to be typed.
                text = Self.text(FinancePointsInput.parse(text) ?? clear())
                endEditing()
            }
            // Leaving the app mid-edit never moves focus; see `AmountTextField`.
            .onChange(of: scenePhase) { _, phase in
                guard isFocused, phase != .active else { return }
                endEditing()
            }
            // No Change tapped, or a partner's edit. In a field with focus and
            // nothing typed too: left empty, it took No Change back again the
            // moment focus moved on.
            .onChange(of: amount) { _, newAmount in
                guard !isFocused || FinancePointsInput.parse(text) == nil else { return }
                text = Self.text(newAmount)
            }
    }

    private static func text(_ amount: Int?) -> String { amount?.formatted() ?? "" }
}

/// One person's points under the Summary's net worth: their total, apart
/// from the money.
struct PointsPersonRow: View {
    let group: FinancePointsGroup

    var body: some View {
        AcrossRow(spacing: 8) {
            OwnerBadge(owner: group.owner)
            Text(group.title)
            Spacer()
            Text(group.total.summary)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

extension SharedFinancePointsAccount {
    /// Its row under "Expiring soon", apart from its own in the same list.
    var expiringRowID: String { "expiring " + objectID.uriRepresentation().absoluteString }
}

/// "Harbor Hotels expires Mar 3, 2027", in the warning colour.
struct PointsExpiryRow: View {
    let account: SharedFinancePointsAccount

    var body: some View {
        if let text = account.expiryText() {
            AcrossRow(spacing: 8) {
                Image(systemName: "clock.badge.exclamationmark")
                    .foregroundStyle(.moduleWarning)
                    .accessibilityHidden(true)
                Text(account.displayName)
                    .lineLimit(1)
                Spacer()
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(.moduleWarning)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// The Summary's points, on the phone and the Mac: each person's total and
/// what expires soon. Nothing at all without a points account.
struct PointsSummaryRows: View {
    let accounts: [SharedFinancePointsAccount]

    var body: some View {
        ForEach(FinancePointsGrouping.byOwner(accounts)) { PointsPersonRow(group: $0) }
        ForEach(FinancePointsGrouping.expiringSoon(accounts)) { PointsExpiryRow(account: $0) }
    }
}
