import Core
import SwiftUI

/// Cooking mode's first page, above the list: "Gather", and how much of it is
/// out.
struct GatherHeader: View {
    let gathered: Int
    let total: Int

    // Points, scaled, all over this page and not text styles: the Mac's title
    // is 17 points, and this is read from across the kitchen there too.
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 44
    @ScaledMetric(relativeTo: .title2) private var countSize: CGFloat = 22

    var body: some View {
        VStack(spacing: 12) {
            // Beside each other, until the text is too large for that.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    title
                    Spacer(minLength: 0)
                    count
                }
                VStack(alignment: .leading, spacing: 2) {
                    title
                    count
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 4)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(total > 0 ? "Gather, \(gathered) of \(total)" : "Gather")
            .accessibilityAddTraits(.isHeader)
            CookingBar(progress: total > 0 ? Double(gathered) / Double(total) : 0)
        }
    }

    private var title: some View {
        let size = min(size, 62)
        return Text("Gather")
            .font(.system(size: size, weight: .bold))
            .tracking(-size * 0.03)
            .lineLimit(1)
            .fixedSize()
    }

    @ViewBuilder
    private var count: some View {
        if total > 0 {
            Text("\(gathered) of \(total)")
                // Full size took a line of its own at the largest text sizes, and
                // left room on the page for one thing to take out.
                .font(.system(size: min(countSize, 34), weight: .semibold))
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(gathered)))
                .lineLimit(1)
                .fixedSize()
        }
    }
}

/// What to take out, part by part, each row a tick. The words are the note's
/// own; only what's listed is a guess, and it can be put right here.
struct GatherPage: View {
    let list: GatherList
    let ticked: Set<String>
    /// There's something to go back to the beginning of.
    let canStartOver: Bool
    let toggle: (GatherList.Item) -> Void
    /// Changes what's on the list. Nil for someone who can only view the
    /// cookbook: it's a change to the recipe, for everyone who has it.
    let change: ((_ edit: (inout RecipeCorrections) -> Void) -> Void)?
    let startOver: () -> Void

    @State private var isAdding = false
    @State private var adding = ""
    @State private var isStartingOver = false
    @ScaledMetric(relativeTo: .title2) private var size: CGFloat = GatherRow.size

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if list.isEmpty {
                Text("Nothing to take out")
                    .font(.system(size: size, weight: .medium))
                    .foregroundStyle(RecipeColors.secondary)
                    .frame(minHeight: 46)
            }
            ForEach(list.groups) { group in
                VStack(alignment: .leading, spacing: 4) {
                    GatherGroupHeading(group: group, isFirst: group.id == list.groups.first?.id)
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(group.items) { row($0, in: group) }
                    }
                }
            }
            if change != nil { addRow }
            footer
        }
        .textPrompt("Add Something", isPresented: $isAdding, text: $adding, prompt: "What to take out") {
            let text = adding
            change? { $0.add(text) }
        }
    }

    // MARK: - Rows

    @ViewBuilder
    private func row(_ item: GatherList.Item, in group: GatherList.Group) -> some View {
        let row = GatherRow(item: item, part: group.title, isTicked: ticked.contains(item.id)) { toggle(item) }
        if let change {
            // Hold it down, or right-click. "Not Something to Take Out" is about
            // the note; what the person typed themselves only comes off again.
            let title = item.isAdded ? "Remove" : "Not Something to Take Out"
            row
                .contextMenu {
                    Button(title, systemImage: "minus.circle") { change { $0.leaveOut(item) } }
                }
                .accessibilityAction(named: title) { change { $0.leaveOut(item) } }
        } else {
            row
        }
    }

    private var addRow: some View {
        Button {
            adding = ""
            isAdding = true
        } label: {
            GatherRowLayout {
                Image(systemName: "plus")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(RecipeColors.accentText)
            } words: {
                Text("Add Something").foregroundStyle(RecipeColors.accentText)
            }
        }
        .buttonStyle(.plain)
    }

    /// Below everything there is to take out, and quiet: hardly ever wanted.
    @ViewBuilder
    private var footer: some View {
        let canPutBack = change != nil && !list.leftOut.isEmpty
        if canStartOver || canPutBack {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { footerButtons(canPutBack: canPutBack) }
                VStack(alignment: .leading, spacing: 10) { footerButtons(canPutBack: canPutBack) }
            }
            .buttonStyle(RecipeQuietButtonStyle())
            .padding(.top, 8)
        }
    }

    @ViewBuilder
    private func footerButtons(canPutBack: Bool) -> some View {
        if canPutBack, let change {
            Menu {
                Section("Put Back") {
                    ForEach(list.leftOut) { item in
                        Button { change { $0.putBack(item) } } label: { Text(verbatim: item.text) }
                    }
                }
            } label: {
                Text("\(list.leftOut.count) Left Out")
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        if canStartOver {
            Button("Start Over") { isStartingOver = true }
                // On the button, which is what it points at on an iPhone now.
                .confirmationDialog("Start over?", isPresented: $isStartingOver, titleVisibility: .visible) {
                    Button("Start Over", role: .destructive, action: startOver)
                } message: {
                    Text("This unticks everything, and cooking starts at the first line again.")
                }
        }
    }
}

/// "Pan", with its icon. Lines that came with no heading have none here either:
/// a thin line tells them from the part above.
private struct GatherGroupHeading: View {
    let group: GatherList.Group
    let isFirst: Bool

    @ScaledMetric(relativeTo: .headline) private var size: CGFloat = 17

    var body: some View {
        if let title = group.title {
            heading { RecipeGlyphView(RecipeGlyph(group.place), size: 22) } title: { Text(verbatim: title) }
        } else if group.isAdded {
            heading { Image(systemName: "square.and.pencil").fontWeight(.semibold) } title: { Text("Added") }
        } else if !isFirst {
            Divider().padding(.vertical, 4)
        }
    }

    private func heading(@ViewBuilder icon: () -> some View, @ViewBuilder title: () -> some View) -> some View {
        HStack(spacing: 8) {
            icon().accessibilityHidden(true)
            title()
        }
        .font(.system(size: size, weight: .bold))
        .foregroundStyle(RecipeColors.accentText)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// One thing to take out. The whole row ticks it.
private struct GatherRow: View {
    let item: GatherList.Item
    let part: String?
    let isTicked: Bool
    let toggle: () -> Void

    static let size: CGFloat = 22
    @ScaledMetric(relativeTo: .title2) private var size: CGFloat = Self.size

    private var words: AttributedString {
        item.segments.reduce(into: AttributedString()) { text, segment in
            var piece = AttributedString(segment.text)
            if segment.mark != nil { piece.font = .system(size: size, weight: .bold) }
            text += piece
        }
    }

    var body: some View {
        Button(action: toggle) {
            GatherRowLayout {
                if isTicked {
                    Circle().fill(RecipeColors.accent)
                    Image(systemName: "checkmark")
                        .font(.system(size: 15, weight: .heavy))
                        .foregroundStyle(RecipeColors.onAccent)
                } else {
                    Circle().strokeBorder(RecipeColors.dashed, lineWidth: 2)
                }
            } words: {
                Text(words)
                    .strikethrough(isTicked)
                    .foregroundStyle(isTicked ? AnyShapeStyle(RecipeColors.secondary) : AnyShapeStyle(.primary))
            }
        }
        .buttonStyle(.plain)
        // "salt, pan": the same thing can be in two parts' lists.
        .accessibilityLabel([item.text, part].compactMap { $0 }.joined(separator: ", "))
        .accessibilityValue(isTicked ? "gathered" : "not gathered")
        .accessibilityAddTraits(.isToggle)
    }
}

/// A circle and words beside it, the circle level with the first line of them.
private struct GatherRowLayout<Mark: View, Words: View>: View {
    @ViewBuilder let mark: Mark
    @ViewBuilder let words: Words

    @ScaledMetric(relativeTo: .title2) private var size: CGFloat = GatherRow.size

    var body: some View {
        // Half a capital's height above the baseline, at any text size.
        let middle = size * 0.35
        let circle = min(30 * size / GatherRow.size, 44)
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            ZStack { mark }
                .frame(width: 30, height: 30)
                .scaleEffect(circle / 30)
                .frame(width: circle, height: circle)
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + middle }
                // VoiceOver took the tick for "selected", on top of "gathered".
                .accessibilityHidden(true)
            words
                .font(.system(size: size, weight: .medium))
                .tracking(-0.4)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
        .contentShape(Rectangle())
    }
}
