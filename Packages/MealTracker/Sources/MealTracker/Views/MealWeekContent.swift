import Core
import CoreData
import SwiftUI

/// One week in full, this one or one long gone: a list of days on the phone,
/// a table on the Mac. Tapping a slot opens it.
struct MealWeekContent: View {
    let week: MealWeek
    let today: MealDay
    let shelf: MealShelf

    @Environment(\.moduleLayout) private var layout
    @State private var editing: MealSlotRef?

    var body: some View {
        let board = MealBoard(shelf.meals, week: week, roster: shelf.roster, today: today)
        Group {
            if layout == .sidebar {
                MacMealTable(board: board, shelf: shelf, editing: $editing)
            } else {
                List {
                    ForEach(board.days) { day in
                        Section {
                            // A row and not the section's header: scrolling to
                            // today stops at its first row, and left a header
                            // out of sight above it.
                            MealDayHeader(day: day)
                                .id(day.day)
                            ForEach(day.slots) { plan in
                                MealSlotButton(plan: plan, shelf: shelf, editing: $editing) {
                                    MealSlotRow(plan: plan, canAdd: $0)
                                }
                            }
                        }
                    }
                    Section {} footer: { MealSharingNote(planners: shelf.planners) }
                }
            }
        }
        .refreshesFromCloud()
        .sheet(item: $editing) { MealSlotEditor(plan: shelf.plan($0), today: today) }
    }
}

/// "Monday 21 Dec", with today's in the accent.
private struct MealDayHeader: View {
    let day: MealBoard.Day

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(MealDayText.weekday(day.day))
                .fontWeight(.semibold)
            Text(MealDayText.date(day.day))
                // Not `.secondary`, which would be a faint version of today's accent.
                .foregroundStyle(Color.secondary)
            Spacer(minLength: 8)
            if day.isToday { TodayBadge() }
        }
        .font(.subheadline)
        .foregroundStyle(day.isToday ? AnyShapeStyle(MealTrackerModule.accent.color) : AnyShapeStyle(.primary))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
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
    @Binding var editing: MealSlotRef?
    /// Handed whether a meal can be added here.
    @ViewBuilder let content: (Bool) -> Content

    @Environment(\.managedObjectContext) private var context
    @Environment(\.mealsPersistentContainer) private var container

    private var desk: MealDesk { MealDesk(context: context, container: container) }

    var body: some View {
        let canAdd = shelf.canAdd(in: container)
        let canClear = plan.meals.contains { shelf.canEdit($0.id, in: container) }
        Button { editing = plan.ref } label: {
            content(canAdd)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // Nothing there and nothing to add: it would open on an empty form.
        .disabled(plan.isEmpty && !canAdd)
        .accessibilityLabel("\(MealDayText.weekday(plan.day)) \(plan.slot.title.lowercased()): \(plan.lines.isEmpty ? "nothing planned" : plan.lines.map(\.sentence).joined(separator: ", "))")
        .accessibilityHint(canAdd || canClear ? "Edits it" : "Shows it")
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if canClear {
                Button("Clear", systemImage: "trash", action: clear)
                    .tint(.red)
            }
        }
        .contextMenu {
            if canAdd || canClear {
                Button(plan.isEmpty ? "Plan \(plan.slot.title)" : "Edit", systemImage: "pencil") { editing = plan.ref }
                if plan.isEmpty {
                    Button("Not Eating at Home", systemImage: "house.slash") { mark(.notNeeded) }
                    Button("Not Decided", systemImage: "questionmark.circle") { mark(.undecided) }
                }
                if canClear {
                    Divider()
                    Button("Clear \(plan.slot.title)", systemImage: "trash", role: .destructive, action: clear)
                }
            } else {
                // A view-only share: a menu that opened on nothing looked broken.
                Text("Shared with you · View only")
            }
        }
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
    @ScaledMetric(relativeTo: .subheadline) private var labelWidth = 54.0

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        layout {
            Text(plan.slot.title)
                .font(.subheadline)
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
                    .foregroundStyle(canAdd ? AnyShapeStyle(MealTrackerModule.accent.color) : AnyShapeStyle(.secondary))
            }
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

/// The week as the table people already keep: a row a day, a column a meal.
private struct MacMealTable: View {
    let board: MealBoard
    let shelf: MealShelf
    @Binding var editing: MealSlotRef?

    private static let dayWidth: CGFloat = 130

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        Text("Day").frame(width: Self.dayWidth, alignment: .leading)
                        ForEach(MealSlot.allCases, id: \.self) { slot in
                            Text(slot.title)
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
                MealSharingNote(planners: shelf.planners)
            }
            .padding(20)
            .readableWidthInSidebar(1000)
        }
    }

    private func row(_ day: MealBoard.Day) -> some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(MealDayText.weekday(day.day))
                    .fontWeight(.semibold)
                    .foregroundStyle(day.isToday ? AnyShapeStyle(MealTrackerModule.accent.color) : AnyShapeStyle(.primary))
                Text(MealDayText.date(day.day))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if day.isToday { TodayBadge().padding(.top, 2) }
            }
            .frame(width: Self.dayWidth, alignment: .leading)
            .padding(.vertical, 12)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            ForEach(day.slots) { plan in
                Divider()
                MealSlotButton(plan: plan, shelf: shelf, editing: $editing) {
                    MealSlotLines(plan: plan, canAdd: $0)
                        .padding(12)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
        }
        .padding(.leading, 14)
        .frame(minHeight: 60)
        .fixedSize(horizontal: false, vertical: true)
        .background(day.isToday ? AnyShapeStyle(MealTrackerModule.accent.color.opacity(0.08)) : AnyShapeStyle(.clear))
    }
}
