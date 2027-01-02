import Core
import CoreData
import SwiftUI

/// One week in full, this one or one long gone: a list of days on the phone,
/// a table on the Mac. Tapping a slot opens it.
struct MealWeekContent<Prep: View>: View {
    let week: MealWeek
    let today: MealDay
    let shelf: MealShelf
    @Binding var sheet: MealWeekSheet?
    /// What there is to get ready, over today.
    @ViewBuilder let prep: Prep

    @Environment(\.moduleLayout) private var layout

    var body: some View {
        let board = MealBoard(shelf.meals, week: week, roster: shelf.roster, today: today, times: shelf.household.times)
        Group {
            if layout == .sidebar {
                MacMealTable(board: board, shelf: shelf, sheet: $sheet, prep: prep)
            } else {
                let (ahead, earlier) = board.fromToday
                ModuleList {
                    prep
                    ForEach(ahead) { section($0) }
                    if !earlier.isEmpty {
                        Section {} footer: {
                            Text("Earlier this week")
                                .lookFont(19, .semibold, tracking: -0.4, relativeTo: .title3)
                                .foregroundStyle(Look.ink)
                                .accessibilityAddTraits(.isHeader)
                        }
                        ForEach(earlier) { section($0) }
                    }
                    Section {} footer: { MealSharingNote(household: shelf.household) }
                }
                // Another week starts at its top.
                .id(week)
            }
        }
        .refreshesFromCloud()
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .edit(let ref): MealSlotEditor(plan: shelf.plan(ref), times: shelf.household.times, today: today)
            case .move(let ref): MealMoveSheet(plan: shelf.plan(ref))
            }
        }
    }

    private func section(_ day: MealBoard.Day) -> some View {
        Section {
            ForEach(day.slots) { plan in
                MealSlotButton(plan: plan, shelf: shelf, sheet: $sheet) {
                    MealSlotRow(plan: plan, canAdd: $0)
                }
            }
        } header: {
            MealDayHeader(day: day, add: shelf.canAdd ? { sheet = .edit(.extra(on: day.day)) } : nil)
        }
        .textCase(nil)
    }
}

extension MealWeekContent where Prep == EmptyView {
    init(week: MealWeek, today: MealDay, shelf: MealShelf, sheet: Binding<MealWeekSheet?>) {
        self.init(week: week, today: today, shelf: shelf, sheet: sheet) { EmptyView() }
    }
}

/// What a meal in the week opens.
enum MealWeekSheet: Identifiable, Equatable {
    case edit(MealSlotRef)
    case move(MealSlotRef)

    var id: String {
        switch self {
        case .edit(let ref): "edit.\(ref.id)"
        case .move(let ref): "move.\(ref.id)"
        }
    }
}

/// "Today", or "Monday", with its date and a way to add a fourth meal, or a
/// fifth, to it.
private struct MealDayHeader: View {
    let day: MealBoard.Day
    /// Nil for someone who can't.
    let add: (() -> Void)?

    var body: some View {
        HStack(spacing: 8) {
            title
            if let add {
                Button(action: add) {
                    Image(systemName: "plus")
                        .font(.body.weight(.medium))
                        .foregroundStyle(Look.blue)
                        .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                        .contentShape(.rect)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Add a meal on \(MealDayText.weekday(day.day))")
            }
        }
        .padding(.vertical, -4)
    }

    private var title: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(day.isToday ? "Today" : MealDayText.weekday(day.day))
                .lookFont(17, .semibold, tracking: -0.2)
                .foregroundStyle(Look.ink)
            Text(day.isToday ? "\(MealDayText.weekday(day.day)), \(MealDayText.date(day.day))" : MealDayText.date(day.day))
                .lookFont(15, relativeTo: .subheadline)
                .foregroundStyle(Look.secondary)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// The week's one navy card: what's next to eat, or dinner still to plan.
struct NextMealCard: View {
    let ahead: MealAhead
    let canAdd: Bool
    let open: (MealSlotRef) -> Void

    var body: some View {
        if let dinner = ahead.openDinner {
            VStack(alignment: .leading, spacing: 16) {
                words("Tonight", "Nothing planned", "")
                if canAdd { SoftButton("Plan dinner") { open(dinner.ref) } }
            }
            .modifier(NavyLead())
        } else if let next = ahead.coming.first, let line = next.headline {
            Button { open(next.ref) } label: {
                words(ahead.when(next), line.title, MealAhead.eaters(line), time: next.time.map { ClockTime.text($0) } ?? "")
                    .modifier(NavyLead())
            }
            .buttonStyle(.pressable)
            .accessibilityHint("Opens the meal")
        }
    }

    private func words(_ when: String, _ title: String, _ eaters: String, time: String = "") -> some View {
        let navy = Look.Tone.navy
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(when)
                Spacer(minLength: 8)
                Text(time)
            }
            .lookFont(15, .medium, relativeTo: .subheadline)
            .foregroundStyle(navy.secondary)
            Text(title)
                .lookFont(26, .semibold, tracking: -0.7, relativeTo: .title)
                .foregroundStyle(navy.ink)
                .multilineTextAlignment(.leading)
            if !eaters.isEmpty {
                Text(eaters)
                    .lookFont(15, relativeTo: .subheadline)
                    .foregroundStyle(navy.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct NavyLead: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .navyCard()
    }
}

private struct TodayBadge: View {
    var body: some View {
        Text("Today")
            .font(.caption)
            .fontWeight(.semibold)
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(MealTrackerModule.accent.color, in: .capsule)
    }
}

/// A slot that opens its editor, with what else can be done to it in its menu.
private struct MealSlotButton<Content: View>: View {
    let plan: MealSlotPlan
    let shelf: MealShelf
    @Binding var sheet: MealWeekSheet?
    /// Handed whether a meal can be added here.
    @ViewBuilder let content: (Bool) -> Content

    @Environment(\.managedObjectContext) private var context
    @Environment(\.mealsPersistentContainer) private var container

    private var desk: MealDesk { MealDesk(context: context, container: container) }

    var body: some View {
        let canAdd = shelf.canAdd
        let canClear = plan.meals.contains { shelf.canEdit($0.id, in: container) }
        let canMove = !plan.isEmpty && shelf.canEditAll(plan, in: container)
        Button { sheet = .edit(plan.ref) } label: {
            content(canAdd)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // Nothing there and nothing to add: it would open on an empty form.
        .disabled(plan.isEmpty && !canAdd)
        .accessibilityLabel("\(MealDayText.weekday(plan.day)) \(plan.titleInSentence)\(timeSentence): \(plan.lines.isEmpty ? "nothing planned" : plan.lines.map(\.sentence).joined(separator: ", "))")
        .accessibilityHint(canAdd || canClear ? "Edits it" : "Shows it")
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if canClear {
                Button("Remove", systemImage: "trash", action: clear)
                    .tint(.red)
            }
            if canMove {
                Button("Move", systemImage: "arrow.up.arrow.down") { sheet = .move(plan.ref) }
                    .tint(.gray)
            }
        }
        .contextMenu {
            if canAdd || canClear {
                Button(plan.isEmpty ? "Plan \(plan.slot.title)" : "Edit", systemImage: "pencil") { sheet = .edit(plan.ref) }
                if plan.isEmpty {
                    Button("Not Eating at Home", systemImage: "house.slash") { mark(.notNeeded) }
                    Button("Not Decided", systemImage: "questionmark.circle") { mark(.undecided) }
                }
                if canMove {
                    Button("Move or Swap", systemImage: "arrow.up.arrow.down") { sheet = .move(plan.ref) }
                }
                if canClear {
                    Divider()
                    Button("Remove \(plan.title)", systemImage: "trash", role: .destructive, action: clear)
                }
            } else {
                // A view-only share: a menu that opened on nothing looked broken.
                Text("Shared with you · View only")
            }
        }
    }

    private var timeSentence: String {
        plan.time.map { " at \(ClockTime.text($0))" } ?? ""
    }

    private func mark(_ state: MealState) {
        withAnimation { desk.mark(plan.ref, as: state) }
    }

    private func clear() {
        withAnimation { desk.clear(plan.ref) }
    }
}

/// "Lunch" and what it is, side by side, or one above the other when the text
/// is too large for that.
private struct MealSlotRow: View {
    let plan: MealSlotPlan
    let canAdd: Bool

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .subheadline) private var labelWidth = 70.0

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        layout {
            VStack(alignment: .leading, spacing: 1) {
                Text(plan.title)
                    .font(.subheadline)
                if let time = plan.time {
                    Text(ClockTime.text(time))
                        .font(.caption)
                }
            }
                .foregroundStyle(.secondary)
                .frame(width: typeSize.isAccessibilitySize ? nil : labelWidth, alignment: .leading)
            MealSlotLines(plan: plan, canAdd: canAdd)
        }
    }
}

/// What's in a slot: a line for everyone, or one for each exception and one
/// for everyone else.
private struct MealSlotLines: View {
    let plan: MealSlotPlan
    let canAdd: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if plan.isEmpty {
                Text(canAdd ? "Add \(plan.slot.title.lowercased())" : "Nothing planned")
                    // Grey on the phone: most of a new week is these, and blue
                    // ones drowned out the meals there are.
                    .foregroundStyle(canAdd ? AnyShapeStyle(LayoutColor(phone: Look.secondary, mac: MealTrackerModule.accent.color)) : AnyShapeStyle(.secondary))
            }
            let prep = Dictionary(plan.meals.map { ($0.id, $0.prep.count) }, uniquingKeysWith: { first, _ in first })
            ForEach(plan.lines) { line in
                VStack(alignment: .leading, spacing: 1) {
                    if let label = line.label {
                        Text("\(Text("\(label):").foregroundStyle(Color.secondary)) \(meal(line))")
                    } else {
                        meal(line)
                    }
                    if !line.notes.isEmpty {
                        Text(line.notes)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    if let steps = prep[line.id], steps > 0 {
                        MealPrepCaption(text: counted(steps, "prep step"))
                    }
                }
            }
        }
        .multilineTextAlignment(.leading)
    }

    private func meal(_ line: MealSlotPlan.Line) -> Text {
        line.isPlanned
            ? Text(line.text).fontWeight(.medium)
            : Text(line.text).foregroundStyle(Color.secondary)
    }
}

/// The week as the table people already keep: a row a day, a column a meal,
/// and one for whatever else there is.
private struct MacMealTable<Prep: View>: View {
    let board: MealBoard
    let shelf: MealShelf
    @Binding var sheet: MealWeekSheet?
    let prep: Prep

    private let dayWidth: CGFloat = 116

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                prep
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        Text("Day").frame(width: dayWidth, alignment: .leading)
                        ForEach(MealSlot.daily.map(\.title) + ["More"], id: \.self) { title in
                            Text(title)
                                .padding(.leading, 12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 14)
                    .padding(.vertical, 8)
                    .accessibilityHidden(true)
                    ForEach(board.days) { day in
                        Divider()
                        row(day).id(day.day)
                    }
                }
                .background(.background, in: shape)
                .clipShape(shape)
                .overlay(shape.strokeBorder(.separator.opacity(0.7)))
                MealSharingNote(household: shelf.household)
            }
            .padding(20)
            .readableWidthInSidebar(1160)
        }
    }

    private func row(_ day: MealBoard.Day) -> some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(MealDayText.weekday(day.day))
                    .fontWeight(.semibold)
                    .foregroundStyle(day.isToday ? AnyShapeStyle(.moduleAccent) : AnyShapeStyle(.primary))
                Text(MealDayText.date(day.day))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if day.isToday { TodayBadge().padding(.top, 2) }
            }
            .frame(width: dayWidth, alignment: .leading)
            .padding(.vertical, 12)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            ForEach(day.daily) { plan in
                Divider()
                button(plan)
            }
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                ForEach(day.extras) { button($0) }
                if shelf.canAdd {
                    Button("Add Meal", systemImage: "plus") { sheet = .edit(.extra(on: day.day)) }
                        .buttonStyle(.borderless)
                        .padding(12)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(.leading, 14)
        .frame(minHeight: 60)
        .fixedSize(horizontal: false, vertical: true)
        .background(day.isToday ? AnyShapeStyle(MealTrackerModule.accent.color.opacity(0.08)) : AnyShapeStyle(.clear))
    }

    private func button(_ plan: MealSlotPlan) -> some View {
        MealSlotButton(plan: plan, shelf: shelf, sheet: $sheet) { canAdd in
            VStack(alignment: .leading, spacing: 4) {
                // The column's heading says the rest.
                let caption = [plan.slot == .extra ? plan.title : nil, plan.time.map { ClockTime.text($0) }].compactMap { $0 }
                if !caption.isEmpty {
                    Text(caption.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                MealSlotLines(plan: plan, canAdd: canAdd)
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: plan.slot == .extra ? nil : .infinity, alignment: .topLeading)
        }
    }
}
