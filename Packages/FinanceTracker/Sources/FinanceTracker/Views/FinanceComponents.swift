import Core // Only reached on macOS, where Core stands in for the iOS-only SwiftUI API below.
import SwiftUI

/// The owner's initials in a small circle — "B", "S", "J" — on every account
/// and metal row, in their colour. Grey and dashed for no one.
struct OwnerBadge: View {
    let owner: SharedFinanceOwner?
    var size: CGFloat = 20

    var body: some View {
        if let owner {
            ObservedOwnerBadge(owner: owner, size: size)
        } else {
            BadgeCircle(initials: "–", color: .gray, size: size)
                .accessibilityLabel("No one")
        }
    }
}

/// Observes the person, so a colour picked in People shows at once: rows
/// that only read the owner through an account never redrew when it
/// changed — the store had Joint as teal while every badge stayed purple.
private struct ObservedOwnerBadge: View {
    @ObservedObject var owner: SharedFinanceOwner
    let size: CGFloat

    var body: some View {
        BadgeCircle(initials: owner.initials, color: owner.color.color, size: size)
            .accessibilityLabel(owner.name)
    }
}

private struct BadgeCircle: View {
    let initials: String
    let color: Color
    let size: CGFloat

    var body: some View {
        Text(initials)
            .font(.system(size: size * 0.5, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color, in: Circle())
    }
}

extension OwnerColor {
    var color: Color {
        switch self {
        case .blue: .blue
        case .pink: .pink
        case .purple: .purple
        case .orange: .orange
        case .teal: .teal
        case .indigo: .indigo
        case .red: .red
        case .yellow: Color(red: 0.85, green: 0.65, blue: 0.0)
        case .brown: .brown
        case .gray: .gray
        case .green: FinanceTrackerModule.accent.color
        }
    }
}

/// A money field that writes as it's typed. Text-backed — see
/// `FinanceInput` for why `TextField(value:format:)` isn't used. `commit`
/// changes the model; `endEditing` runs when focus leaves, which is where the
/// caller saves.
struct AmountField: View {
    let title: String
    let value: Double
    let commit: (Double) -> Void
    var endEditing: () -> Void = {}

    @FocusState private var focused: Bool

    var body: some View {
        AmountTextField(title: title, value: value, isFocused: focused, commit: commit, endEditing: endEditing)
            .focused($focused)
    }
}

/// `AmountField` with its focus held by the caller, which applies
/// `.focused(_:equals:)` and says whether it's focused — so a grid of them
/// can move to the next on Return (the Mac's month entry).
struct AmountTextField: View {
    let title: String
    let value: Double
    let isFocused: Bool
    let commit: (Double) -> Void
    var endEditing: () -> Void = {}

    @State private var text = ""
    @State private var loaded = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.moduleLayout) private var layout

    /// On the phone a balance nobody is typing in is read, not edited, and
    /// "25000" under a total of "$33,900" took counting.
    private var shownAsRead: Bool { layout == .tabs && !isFocused && abs(value) >= 1000 }

    var body: some View {
        TextField(title, text: $text)
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.trailing)
            .monospacedDigit()
            .opacity(shownAsRead ? 0.02 : 1)
            .overlay(alignment: .trailing) {
                if shownAsRead {
                    Text(value, format: .number.precision(.fractionLength(0...2)))
                        .monospacedDigit()
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                text = FinanceFormat.editable(value)
            }
            .onChange(of: text) { _, newText in
                guard isFocused, let parsed = FinanceInput.parse(newText), parsed != value else { return }
                commit(parsed)
            }
            .onChange(of: isFocused) { _, isFocused in
                guard !isFocused else { return }
                // A cleared field means zero, but only once the reader's done
                // with it — mid-edit an empty field is just a new figure
                // about to be typed.
                if text.trimmingCharacters(in: .whitespaces).isEmpty, value != 0 {
                    commit(0)
                }
                text = FinanceFormat.editable(FinanceInput.parse(text) ?? 0)
                endEditing()
            }
            // Leaving the app mid-edit never moves focus, so the figure typed
            // was changed in memory but never saved, and lost if the system
            // then ended the app.
            .onChange(of: scenePhase) { _, phase in
                guard isFocused, phase != .active else { return }
                endEditing()
            }
            // A partner's edit arriving while the field isn't being typed in.
            .onChange(of: value) { _, newValue in
                guard !isFocused else { return }
                text = FinanceFormat.editable(newValue)
            }
    }
}

/// A person's initials and name — the sub-heading over their accounts within
/// a category, or over their gold or silver — with what they add up to.
struct OwnerGroupHeader: View {
    let owner: SharedFinanceOwner?
    let title: String
    /// Money, or points and miles.
    let detail: String

    init(owner: SharedFinanceOwner?, title: String, detail: String) {
        self.owner = owner
        self.title = title
        self.detail = detail
    }

    init(owner: SharedFinanceOwner?, title: String, total: Double) {
        self.init(owner: owner, title: title, detail: FinanceFormat.money(total))
    }

    init(group: AccountGroup, total: Double) {
        self.init(owner: group.owner, title: group.title, total: total)
    }

    var body: some View {
        AcrossRow(spacing: 8) {
            OwnerBadge(owner: owner)
            Text(title)
                .font(.subheadline.weight(.semibold))
            Spacer()
            Text(detail)
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }
}

/// A rounded selectable chip — card filters, categories, locations.
struct FinanceChip: View {
    let title: String
    var detail: String = ""
    let isSelected: Bool
    /// In a card, where a chip as white as the card was only its words.
    var isInCard = false
    let action: () -> Void
    @Environment(\.moduleLayout) private var layout

    private var onChosen: LayoutColor { LayoutColor(phone: .white, mac: LayoutColor.moduleOnAccent.mac) }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title)
                if !detail.isEmpty {
                    Text(detail)
                        .foregroundStyle(isSelected ? AnyShapeStyle(onChosen.opacity(0.85)) : AnyShapeStyle(.moduleQuiet))
                        .monospacedDigit()
                }
            }
            .font(.subheadline)
            .fontWeight(isSelected ? .semibold : .regular)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(minHeight: layout == .sidebar ? nil : 44)
            .foregroundStyle(isSelected ? onChosen : .modulePlain)
            .background(
                isSelected ? LayoutColor(phone: Look.chosen, mac: FinanceTrackerModule.accent.color) : LayoutColor(phone: isInCard ? Look.soft : Look.card, mac: .secondary.opacity(0.12)),
                in: Capsule()
            )
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }
}

/// A horizontal run of chips that scrolls when it doesn't fit.
struct ChipRow<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                content
            }
            .padding(.vertical, 2)
        }
    }
}

/// "+$1,204" in green or "−$310" in red, for changes month to month.
struct DeltaText: View {
    let delta: Double?
    /// For liabilities, going down is the good direction.
    var upIsGood = true

    var body: some View {
        if let delta, delta.rounded() != 0 {
            Text(FinanceFormat.signedMoney(delta))
                .monospacedDigit()
                .foregroundStyle((delta > 0) == upIsGood ? .moduleGood : .moduleBad)
        }
    }
}
