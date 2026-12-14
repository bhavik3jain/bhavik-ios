import Core
import SwiftUI

/// What the editor can do to a recipe it's showing. Nil on the recipe's own
/// page, which only shows it.
struct RecipeStationEditing {
    /// Puts the cursor on that line of the note.
    let editLine: (RecipeLine) -> Void
    /// Opens the icon and "goes into" for a part.
    let correct: (RecipeGroup) -> Void
    let firstLines: FirstLinesChoice?
    let chooseFirstLines: (String?) -> Void
}

/// A recipe laid out by where things happen: the pan and the bowl down the
/// side with a line from one into the other, parts that fold, or plain cards
/// when the note never says where. The page and the editor's preview are this
/// same view.
struct RecipeStationsView: View {
    let note: RecipeNote
    /// Lines that are word for word in every way, and what's said beside them.
    var shared: (lines: Set<String>, label: String) = ([], "")
    /// Room for the pan and the bowl side by side.
    var isWide = false
    var startTimer: ((RecipeLine, Int) -> Void)?
    var openLink: ((RecipeLink) -> Void)?
    var editing: RecipeStationEditing?

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let plan = RecipeStationPlan(note)
        switch plan.style {
        case .parts:
            PartsView(plan: plan, card: card)
        case .plain:
            VStack(alignment: .leading, spacing: 14) {
                ForEach(plan.stations) { station in card(station, showsIcon: false) }
            }
        case .stations:
            if typeSize.isAccessibilitySize {
                // The lanes take a third of the width, which left three letters
                // a line at the largest sizes. The icon moves into the card and
                // "Goes into Pan" is said in words.
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(plan.stations) { station in card(station, showsIcon: true) }
                }
            } else {
                StationLanes(plan: plan, isWide: isWide, isEditing: editing != nil) { card($0, showsIcon: false) }
            }
        }
    }

    private func card(_ station: RecipeStationPlan.Station, showsIcon: Bool) -> StationCard {
        StationCard(
            station: station, showsIcon: showsIcon, shared: shared,
            startTimer: startTimer, openLink: openLink, editing: editing
        )
    }
}

// MARK: - The lanes

private struct StationIconKey: PreferenceKey {
    static let defaultValue: [Int: Anchor<CGRect>] = [:]
    static func reduce(value: inout [Int: Anchor<CGRect>], nextValue: () -> [Int: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

private struct StationLanes: View {
    let plan: RecipeStationPlan
    let isWide: Bool
    let isEditing: Bool
    let card: (RecipeStationPlan.Station) -> StationCard

    static let icon: CGFloat = 36
    private static let gap: CGFloat = 10

    var body: some View {
        let rows = isWide ? plan.wideRows : plan.stations.map { [$0] }
        // A line crossing under two cards needs more room than one curving in
        // beside a single card.
        let joinGap: CGFloat = rows.contains { $0.count > 1 } ? 56 : RecipeStationLines.joinHeight
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.first?.id) { index, row in
                HStack(alignment: .top, spacing: 28) {
                    ForEach(row) { station in
                        lane(station, isPaired: row.count > 1)
                    }
                }
                .padding(.top, index == 0 ? 0 : row.contains(where: \.branchJoins) ? joinGap : 14)
            }
            if plan.endsWithJoin {
                Color.clear.frame(height: 48)
            }
        }
        .backgroundPreferenceValue(StationIconKey.self) { anchors in
            GeometryReader { proxy in
                LanesDrawing(lines: RecipeStationLines(plan: plan, icons: anchors.mapValues { proxy[$0] }, foot: proxy.size.height))
            }
            .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private func lane(_ station: RecipeStationPlan.Station, isPaired: Bool) -> some View {
        if station.group.isOnlyLinks {
            card(station)
        } else {
            // One above the other, a bowl stands in a lane of its own with the
            // pan's line running past it, and the pan's own card stands clear
            // when the bowl's line runs past that. Side by side neither has to.
            let hasBranchLane = station.usesBranchLane && !isPaired
            HStack(alignment: .top, spacing: Self.gap) {
                if hasBranchLane, station.lane == .branch { emptyLane }
                icon(station)
                if hasBranchLane, station.lane == .main { emptyLane }
                card(station)
            }
        }
    }

    private var emptyLane: some View { Color.clear.frame(width: Self.icon, height: Self.icon) }

    private func icon(_ station: RecipeStationPlan.Station) -> some View {
        StationIcon(station: station, size: Self.icon, isUndecided: isEditing && station.group.heading == nil && station.group.place == nil)
            .anchorPreference(key: StationIconKey.self, value: .bounds) { [station.id: $0] }
    }
}

private struct LanesDrawing: View {
    let lines: RecipeStationLines

    var body: some View {
        let style = StrokeStyle(lineWidth: 4, lineCap: .butt, lineJoin: .round)
        ZStack {
            ForEach(Array(lines.branches.enumerated()), id: \.offset) { _, steps in
                Self.path(steps).stroke(RecipeColors.branch, style: style)
            }
            ForEach(Array(lines.main.enumerated()), id: \.offset) { _, steps in
                Self.path(steps).stroke(RecipeColors.accent, style: style)
            }
        }
    }

    private static func path(_ steps: [RecipeStationLines.Step]) -> Path {
        steps.reduce(into: Path()) { path, step in
            switch step {
            case .move(let point): path.move(to: point)
            case .line(let point): path.addLine(to: point)
            case .curve(let to, let first, let second): path.addCurve(to: to, control1: first, control2: second)
            case .corner(let to, let around): path.addQuadCurve(to: to, control: around)
            }
        }
    }
}

/// The pan in its red circle, or the bowl in its ring.
struct StationIcon: View {
    let station: RecipeStationPlan.Station
    var size: CGFloat = 36
    /// The editor's first lines, before anyone has said where they go.
    var isUndecided = false

    @Environment(\.moduleLayout) private var layout

    var body: some View {
        ZStack {
            if isUndecided {
                Circle().strokeBorder(RecipeColors.dashed, style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
            } else if station.lane == .branch, station.group.goesInto != nil {
                Circle().fill(layout == .sidebar ? RecipeColors.cardInWindow : RecipeColors.card)
                Circle().strokeBorder(RecipeColors.branch, lineWidth: 2.5)
                glyph(22).foregroundStyle(RecipeColors.accentText)
            } else if station.group.place == nil {
                // Nothing says where, so it's a list and not a place: the pale
                // circle, opaque, because a line can run behind it.
                Circle().fill(RecipeColors.tint)
                glyph(22).foregroundStyle(RecipeColors.accentText)
            } else {
                Circle().fill(RecipeColors.accent)
                glyph(24).foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func glyph(_ points: CGFloat) -> some View {
        RecipeGlyphView(fixed: RecipeGlyph(station.group.place), size: points * size / 36)
    }
}

// MARK: - A part's card

struct StationCard: View {
    let station: RecipeStationPlan.Station
    /// The icon inside the card, where there's no room for lanes.
    let showsIcon: Bool
    let shared: (lines: Set<String>, label: String)
    let startTimer: ((RecipeLine, Int) -> Void)?
    let openLink: ((RecipeLink) -> Void)?
    let editing: RecipeStationEditing?

    private var group: RecipeGroup { station.group }
    private var choice: FirstLinesChoice? { editing?.firstLines.flatMap { $0.groupID == group.id ? $0 : nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if let heading = group.heading {
                StationHeading(station: station, heading: heading, showsIcon: showsIcon, correct: editing.map { editing in { editing.correct(group) } })
            } else if showsIcon, group.place != nil {
                StationIcon(station: station)
            }
            StationLinesList(group: group, shared: shared, startTimer: startTimer, openLink: openLink, editLine: editing?.editLine)
            if let choice, let editing {
                FirstLinesQuestion(choice: choice, choose: editing.chooseFirstLines)
                    .padding(.top, 5)
            }
        }
        .padding(.top, group.heading == nil ? 16 : 14)
        .padding([.horizontal, .bottom], 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .recipeCard()
        .accessibilityElement(children: .contain)
    }
}

/// "Pan", with the heading it's under when that had nothing of its own.
struct StationHeading: View {
    let station: RecipeStationPlan.Station
    let heading: RecipeHeading
    var showsIcon = false
    var correct: (() -> Void)?

    @Environment(\.moduleLayout) private var layout

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(station.group.labels) { label in
                Text(verbatim: label.title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(RecipeColors.secondary)
            }
            HStack(alignment: .center, spacing: 10) {
                if showsIcon, station.group.place != nil {
                    StationIcon(station: station)
                }
                Text(verbatim: heading.title)
                    .font(layout == .sidebar ? .system(size: 19, weight: .bold) : .title3.weight(.bold))
                    .accessibilityLabel(station.goesInto.map { "\(heading.title), goes into \($0)" } ?? heading.title)
                    .accessibilityAddTraits(.isHeader)
                if let correct {
                    Spacer(minLength: 0)
                    Button(action: correct) {
                        Image(systemName: "pencil")
                            .foregroundStyle(RecipeColors.secondary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.vertical, -10)
                    .padding(.trailing, -12)
                    .accessibilityLabel("Change \(heading.title)’s icon, or what it goes into")
                }
            }
            if showsIcon, let goesInto = station.goesInto {
                Text("Goes into \(goesInto)")
                    .font(.subheadline)
                    .foregroundStyle(RecipeColors.secondary)
                    .accessibilityHidden(true)
            }
        }
    }
}

/// A part's lines, with their numbers as typed down the side when it has any.
struct StationLinesList: View {
    let group: RecipeGroup
    let shared: (lines: Set<String>, label: String)
    let startTimer: ((RecipeLine, Int) -> Void)?
    let openLink: ((RecipeLink) -> Void)?
    var editLine: ((RecipeLine) -> Void)?

    @ScaledMetric(relativeTo: .subheadline) private var numberWidth: CGFloat = 22
    @Environment(\.moduleLayout) private var layout
    @Environment(\.dynamicTypeSize) private var typeSize

    private var isNumbered: Bool { group.lines.contains { $0.number != nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(group.blocks) { block in
                if let subheading = block.subheading {
                    Text(verbatim: subheading.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(RecipeColors.accentText)
                        .padding(.top, block.id == 0 ? 0 : 10)
                        .accessibilityAddTraits(.isHeader)
                }
                ForEach(block.lines.filter { !$0.text.isEmpty }) { line in
                    row(line)
                        // A gap left in the note is a gap here.
                        .padding(.top, line.hasBlankAbove && line.id != block.lines.first?.id ? 8 : 0)
                }
            }
        }
    }

    @ViewBuilder
    private func row(_ line: RecipeLine) -> some View {
        if let link = line.link {
            RecipeLinkRow(link: link, open: openLink)
        } else if let editLine {
            content(line)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture { editLine(line) }
                .accessibilityAction(named: "Change This Line") { editLine(line) }
        } else {
            content(line)
        }
    }

    private func content(_ line: RecipeLine) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            if isNumbered {
                Text(verbatim: line.number ?? "")
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(RecipeColors.secondary)
                    .frame(minWidth: numberWidth, alignment: .trailing)
                    .accessibilityHidden(line.number == nil)
            }
            if line.level > 0 {
                Text(verbatim: "•")
                    .foregroundStyle(RecipeColors.secondary)
                    .padding(.leading, CGFloat(line.level - 1) * 18 + 4)
                    .accessibilityHidden(true)
            }
            if isShared(line), typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 2) {
                    words(line)
                    sharedLabel
                }
            } else {
                words(line)
                if isShared(line) {
                    Spacer(minLength: 0)
                    sharedLabel.fixedSize()
                }
            }
        }
    }

    private func words(_ line: RecipeLine) -> some View {
        RecipeLineView(line: line, style: .page(layout), startTimer: startTimer.map { start in { start(line, $0) } })
    }

    private func isShared(_ line: RecipeLine) -> Bool { shared.lines.contains(line.text) }

    private var sharedLabel: some View {
        Text(verbatim: shared.label)
            .font(.footnote)
            .foregroundStyle(RecipeColors.secondary)
    }
}

/// "No heading on these three. Put them:"
private struct FirstLinesQuestion: View {
    let choice: FirstLinesChoice
    let choose: (String?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            Text(choice.question)
                .font(.subheadline)
                .foregroundStyle(RecipeColors.secondary)
                .fixedSize(horizontal: false, vertical: true)
            RecipeFlowLayout(wordSpacing: 8, lineSpacing: 8) {
                button(choice.alone, isOn: choice.selected == nil) { choose(nil) }
                ForEach(choice.options) { option in
                    button(option.title, isOn: choice.selected == option.id) { choose(option.id) }
                }
            }
        }
    }

    private func button(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if isOn {
                    Image(systemName: "checkmark").imageScale(.small).fontWeight(.bold)
                }
                Text(verbatim: title)
            }
        }
        .buttonStyle(RecipeQuietButtonStyle(isOn: isOn))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

// MARK: - Parts that fold

/// A long recipe in parts with Ingredients and Method of their own: the first
/// open, the rest a line each until they're wanted.
private struct PartsView: View {
    let plan: RecipeStationPlan
    let card: (RecipeStationPlan.Station, Bool) -> StationCard

    /// Parts turned the other way from how they start.
    @State private var turned: Set<Int> = []

    private var firstPart: Int? { plan.stations.first { $0.group.heading != nil }?.id }

    private func isOpen(_ station: RecipeStationPlan.Station) -> Bool {
        (station.id == firstPart) != turned.contains(station.id)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(plan.partCards, id: \.first?.id) { stations in
                if let only = stations.first, only.group.heading == nil {
                    card(only, false)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(stations) { station in
                            if station.id != stations.first?.id { Divider() }
                            PartRow(station: station, card: card(station, false), isOpen: isOpen(station)) {
                                turned.formSymmetricDifference([station.id])
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .recipeCard()
                }
            }
        }
    }
}

private struct PartRow: View {
    let station: RecipeStationPlan.Station
    let card: StationCard
    let isOpen: Bool
    let toggle: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var group: RecipeGroup { station.group }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    if let heading = group.heading { StationHeading(station: station, heading: heading) }
                    if !isOpen {
                        Text(verbatim: group.preview)
                            .font(.subheadline)
                            .foregroundStyle(RecipeColors.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if let editing = card.editing {
                    Button { editing.correct(group) } label: {
                        Image(systemName: "pencil")
                            .foregroundStyle(RecipeColors.secondary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.vertical, -10)
                    .accessibilityLabel("Change \(group.heading?.title ?? "this part")’s icon, or what it goes into")
                }
                Image(systemName: "chevron.down")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(RecipeColors.secondary)
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: turn)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits([.isButton, .isHeader])
            .accessibilityValue(isOpen ? "Open" : "Closed")
            .accessibilityAction(.default, turn)

            if isOpen {
                StationLinesList(
                    group: group, shared: card.shared,
                    startTimer: card.startTimer, openLink: card.openLink, editLine: card.editing?.editLine
                )
                .padding(.bottom, 2)
            }
            // Open or not: lines put into a folded part would otherwise have no
            // way back out.
            if let editing = card.editing, let choice = editing.firstLines, choice.groupID == group.id {
                FirstLinesQuestion(choice: choice, choose: editing.chooseFirstLines)
            }
        }
        .padding(.vertical, 14)
    }

    private func turn() {
        withAnimation(reduceMotion ? nil : .snappy) { toggle() }
    }
}

extension RecipeGroup {
    /// A folded part's one line: what's in it, or its empty subheadings.
    var preview: String {
        let lines = shownLines.prefix(6).map(\.text)
        return (lines.isEmpty ? blocks.compactMap { $0.subheading?.title } : Array(lines)).joined(separator: ", ")
    }
}
