import Core // Also stands in on macOS for the iOS-only SwiftUI API below.
import CoreData
import SwiftUI

/// Where a meal goes: the day and which meal of it, and what happens to what's
/// there.
struct MealMoveFields: View {
    @Binding var move: MealMove
    /// What's at the destination now.
    let there: MealSlotPlan
    let canSwap: Bool
    @Environment(\.moduleLayout) private var layout

    var body: some View {
        Section {
            DatePicker("Day", selection: Binding { move.day.date() } set: { move.day = MealDay($0) }, displayedComponents: .date)
            Picker("Meal", selection: $move.slot) {
                ForEach(MealSlot.allCases, id: \.self) { Text($0.title).tag($0) }
            }
        } header: {
            Text("Day and Meal")
        } footer: {
            if move.isMove, !there.isEmpty {
                Text(canSwap ? "Swaps with \(there.summary)." : "\(there.summary) is there, and it’s shared with you to view only.")
                    .foregroundStyle(canSwap ? Color.secondary : layout == .sidebar ? .orange : Look.red)
            }
        }
    }
}

/// Move or Swap, from the week.
struct MealMoveSheet: View {
    let plan: MealSlotPlan

    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var context
    @Environment(\.mealsPersistentContainer) private var container
    private var fetch = MealFetch()
    @State private var move: MealMove

    init(plan: MealSlotPlan) {
        self.plan = plan
        _move = State(initialValue: MealMove(plan.ref))
    }

    var body: some View {
        let shelf = fetch.shelf
        let there = shelf.plan(move.to)
        let canSwap = shelf.canEditAll(there, in: container)
        SheetStack {
            ModuleForm {
                Section {
                    LabeledContent("\(MealDayText.short(plan.day)) · \(plan.title)", value: plan.summary)
                }
                MealMoveFields(move: $move, there: there, canSwap: canSwap)
            }
            .navigationTitle("Move Meal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(there.isEmpty || !move.isMove ? "Move" : "Swap") {
                        withAnimation { MealDesk(context: context, container: container).move(move) }
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(!move.isMove || !canSwap)
                }
            }
        }
        .moduleTint()
    }
}
