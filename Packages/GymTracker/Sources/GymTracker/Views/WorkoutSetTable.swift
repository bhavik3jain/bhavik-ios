import Core // Only reached on macOS, where Core stands in for the iOS-only SwiftUI API below.
import SwiftData
import SwiftUI

/// A workout's sets to fill in: a section per exercise, each a small table of
/// what was lifted last time and fields for what's being lifted now. The
/// screen of a workout under way and of a finished one being edited.
struct WorkoutSetTable: View {
    let session: WorkoutSession

    @Environment(\.modelContext) private var modelContext
    @State private var showingExercisePicker = false
    /// Here rather than in the rows, whose own state can go when a long
    /// workout scrolls them out of the list.
    @State private var filledTicks = FilledTicks<PersistentIdentifier>()

    var body: some View {
        ModuleList {
            ForEach(session.exerciseGroups) { group in
                ExerciseSection(group: group, session: session, filledTicks: $filledTicks)
            }

            Button {
                showingExercisePicker = true
            } label: {
                Label("Add Exercise", systemImage: "plus")
            }
        }
        .phonePage()
        // So the column headings can be shorter than a full row.
        .environment(\.defaultMinListRowHeight, 0)
        .sheet(isPresented: $showingExercisePicker) {
            ExercisePickerView { exercise in
                session.addSet(of: exercise, in: modelContext)
            }
        }
    }
}

private struct ExerciseSection: View {
    let group: ExerciseGroup
    let session: WorkoutSession
    @Binding var filledTicks: FilledTicks<PersistentIdentifier>

    @Environment(\.modelContext) private var modelContext
    @Environment(\.moduleLayout) private var layout

    var body: some View {
        Section {
            SetColumnHeadings(isCardio: group.exercise.isCardio)
            SetRows(
                sets: group.sets,
                isCardio: group.exercise.isCardio,
                lastTime: LastTime.sets(of: group.exercise, before: session),
                session: session,
                filledTicks: $filledTicks
            )

            Button {
                session.addSet(of: group.exercise, in: modelContext)
            } label: {
                Label("Add Set", systemImage: "plus")
                    .font(.subheadline)
            }
            .foregroundStyle(.moduleAccent)
        } header: {
            Text(group.exercise.name)
                .foregroundStyle(layout == .tabs ? AnyShapeStyle(Look.ink) : AnyShapeStyle(.moduleAccent))
                .font(.headline)
        }
    }
}

/// Apart from its section, which looks through every workout for last time's
/// sets: this is redrawn on every keystroke, since a set's placeholder can
/// come from the one above it.
private struct SetRows: View {
    let sets: [WorkoutSet]
    let isCardio: Bool
    let lastTime: [SetFigures]
    let session: WorkoutSession
    @Binding var filledTicks: FilledTicks<PersistentIdentifier>

    @Environment(\.modelContext) private var modelContext
    @Environment(\.moduleLayout) private var layout

    var body: some View {
        let rows = LastTime.rows(for: sets.map { ($0.figures, $0.isCompleted) }, lastTime: lastTime)
        ForEach(Array(zip(sets, rows).enumerated()), id: \.element.0.persistentModelID) { index, row in
            let (set, lastTime) = row
            SetRow(number: index + 1, set: set, isCardio: isCardio, lastTime: lastTime, filledTicks: $filledTicks)
                .swipeActions(edge: .trailing) { deleteButton(set) }
                .modifier(SidebarContextMenu(isOn: layout == .sidebar) { deleteButton(set) })
        }
    }

    private func deleteButton(_ set: WorkoutSet) -> some View {
        Button("Delete Set", systemImage: "trash", role: .destructive) {
            session.deleteSet(set, in: modelContext)
        }
        // The module's own orange otherwise, the same as Add Set's.
        .tint(.red)
    }
}

/// A right-click menu on the Mac only. On the phone, where swiping does the
/// same, a long press on the row belongs to its text fields.
private struct SidebarContextMenu<Items: View>: ViewModifier {
    let isOn: Bool
    @ViewBuilder let items: () -> Items

    func body(content: Content) -> some View {
        if isOn {
            content
                .contentShape(Rectangle())
                .contextMenu(menuItems: items)
        } else {
            content
        }
    }
}

// MARK: - Columns

extension DynamicTypeSize {
    /// Past this the five columns no longer fit across a phone, and a set's
    /// row is stacked, with its own labels in place of the headings.
    var stacksSetColumns: Bool { self >= .xxLarge }
}

/// The table's columns, for the headings and every row alike, so a heading is
/// always over the figures it names. Last time gets what the others leave.
///
/// `weight` and `reps` hold cardio's distance and time, whose "65:30" needs
/// more room than a number of reps.
private struct SetColumns<Number: View, LastTime: View, Weight: View, Reps: View, Tick: View>: View {
    let isCardio: Bool
    @ViewBuilder let number: Number
    @ViewBuilder let lastTime: LastTime
    @ViewBuilder let weight: Weight
    @ViewBuilder let reps: Reps
    @ViewBuilder let tick: Tick

    /// With the text, or a larger size's figures would be cut off in boxes
    /// made for the default one.
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

    var body: some View {
        HStack(spacing: 8) {
            number.frame(width: 24 * scale, alignment: .leading)
            lastTime.frame(maxWidth: .infinity, alignment: .leading)
            weight.frame(width: 72 * scale)
            reps.frame(width: (isCardio ? 66 : 52) * scale)
            tick.frame(width: 32 * scale)
        }
    }
}

/// Set, Last time, Weight (lb), Reps and a tick, over an exercise's rows. The
/// two fields used to be an unlabelled "0" beside another, with nothing to say
/// which was the weight.
private struct SetColumnHeadings: View {
    let isCardio: Bool

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if !typeSize.stacksSetColumns {
            SetColumns(isCardio: isCardio) {
                Text("Set")
            } lastTime: {
                Text("Last time")
            } weight: {
                Text(SetLabels.first(isCardio: isCardio))
            } reps: {
                Text(SetLabels.second(isCardio: isCardio))
            } tick: {
                Image(systemName: "checkmark")
                    .accessibilityLabel("Done")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.vertical, -4)
            .listRowSeparator(.hidden)
            .accessibilityElement(children: .combine)
        }
    }
}

private enum SetLabels {
    static func first(isCardio: Bool) -> String {
        isCardio ? "Distance (\(DistanceUnit.current().symbol))" : "Weight (\(WeightUnit.current().symbol))"
    }

    static func second(isCardio: Bool) -> String { isCardio ? "Time (min)" : "Reps" }
}

// MARK: - A set

private struct SetRow: View {
    let number: Int
    let set: WorkoutSet
    let isCardio: Bool
    let lastTime: LastTime
    @Binding var filledTicks: FilledTicks<PersistentIdentifier>

    private enum Field: Hashable {
        case weight
        case reps
        case distance
        case time
    }

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.moduleLayout) private var layout
    @FocusState private var focusedField: Field?
    @State private var entry = SetEntry()

    var body: some View {
        // Deleted, here or on another device, while on screen. A row is drawn
        // once more before the list drops it, and reading a deleted record
        // can trap.
        if set.modelContext != nil, !set.isDeleted { content }
    }

    private var content: some View {
        Group {
            if typeSize.stacksSetColumns { stacked } else { columns }
        }
        .toolbar {
            if focusedField != nil {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { focusedField = nil }
                        .fontWeight(.semibold)
                }
            }
        }
        .onAppear { entry.show(set.figures) }
        .onChange(of: set.figures) { _, figures in entry.show(figures) }
        .onChange(of: focusedField) { previous, current in
            switch previous {
            case .weight: entry.weight.end(set.weight)
            case .reps: entry.reps.end(set.reps)
            case .distance: entry.distance.end(set.distance)
            case .time: entry.time.end(set.seconds)
            case .none: break
            }
            switch current {
            case .weight: entry.weight.begin(set.weight)
            case .reps: entry.reps.begin(set.reps)
            case .distance: entry.distance.begin(set.distance)
            case .time: entry.time.begin(set.seconds)
            case .none: break
            }
        }
    }

    private var columns: some View {
        SetColumns(isCardio: isCardio) {
            Text("\(number)")
                .foregroundStyle(.secondary)
                .accessibilityLabel("Set \(number)")
        } lastTime: {
            lastTimeText
                .font(.subheadline)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        } weight: {
            firstField
        } reps: {
            secondField
        } tick: {
            tickButton
        }
    }

    private var stacked: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Set \(number)")
                    .fontWeight(.semibold)
                Spacer()
                tickButton
                    .fixedSize()
            }
            labelled("Last time") { lastTimeText }
            labelled(SetLabels.first(isCardio: isCardio)) { firstField }
            labelled(SetLabels.second(isCardio: isCardio)) { secondField }
        }
        .padding(.vertical, 4)
    }

    private func labelled(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            Text(title)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityHidden(true)
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var lastTimeText: some View {
        Text(SetFormat.lastTime(lastTime.figures))
            .foregroundStyle(.secondary)
            .monospacedDigit()
            .accessibilityLabel("Set \(number) last time")
            .accessibilityValue(lastTime.figures.map { SetFormat.text($0) } ?? "None")
    }

    @ViewBuilder private var firstField: some View {
        if isCardio { distanceField } else { weightField }
    }

    @ViewBuilder private var secondField: some View {
        if isCardio { timeField } else { repsField }
    }

    private var distanceField: some View {
        figureField(
            "Set \(number) distance",
            text: Binding { entry.distance.text } set: { set.distance = entry.distance.type($0, replacing: set.distance) },
            prompt: entry.distance.heldText
                ?? prompt(lastTime.placeholder.distance, SetFormat.editable(lastTime.placeholder.distance)),
            field: .distance
        )
        .keyboardType(.decimalPad)
    }

    private var timeField: some View {
        figureField(
            "Set \(number) time in minutes",
            text: Binding { entry.time.text } set: { set.seconds = entry.time.type($0, replacing: set.seconds) },
            prompt: entry.time.heldText
                ?? prompt(lastTime.placeholder.seconds, SetFormat.editableTime(lastTime.placeholder.seconds)),
            field: .time
        )
        // The number pads have no colon to type "25:30" with.
        .keyboardType(.numbersAndPunctuation)
    }

    private var weightField: some View {
        figureField(
            "Set \(number) weight",
            text: Binding { entry.weight.text } set: { set.weight = entry.weight.type($0, replacing: set.weight) },
            prompt: entry.weight.heldText ?? prompt(lastTime.placeholder.weight, SetFormat.editable(lastTime.placeholder.weight)),
            field: .weight
        )
        .keyboardType(.decimalPad)
    }

    private var repsField: some View {
        figureField(
            "Set \(number) reps",
            text: Binding { entry.reps.text } set: { set.reps = entry.reps.type($0, replacing: set.reps) },
            prompt: entry.reps.heldText ?? prompt(lastTime.placeholder.reps, SetFormat.editable(lastTime.placeholder.reps)),
            field: .reps
        )
        .keyboardType(.numberPad)
    }

    /// What an empty field shows in grey: the figure ticking the set would
    /// record. A ticked set has been answered, and a figure behind its empty
    /// field would read as one that was recorded.
    private func prompt<Value: AdditiveArithmetic>(_ value: Value, _ written: String) -> String {
        value == .zero || set.isCompleted ? "–" : written
    }

    private func figureField(_ label: String, text: Binding<String>, prompt: String, field: Field) -> some View {
        // The Mac draws a plain field's prompt nearly as strongly as its text,
        // so last time's figures looked already entered, and left-aligns one
        // given a colour. There it's drawn over the field instead, and the
        // field's own is clear, kept for VoiceOver to read.
        let drawsPrompt = layout == .sidebar
        return TextField(label, text: text, prompt: drawsPrompt ? Text(prompt).foregroundStyle(.clear) : Text(prompt))
            .textFieldStyle(.plain)
            .labelsHidden()
            .multilineTextAlignment(.center)
            .focused($focusedField, equals: field)
            .accessibilityLabel(label)
            .overlay {
                if drawsPrompt, text.wrappedValue.isEmpty {
                    Text(prompt)
                        .foregroundStyle(.tertiary)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .monospacedDigit()
            .padding(.vertical, 6)
            .padding(.horizontal, 4)
            .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 8))
    }

    private var tickButton: some View {
        Button {
            toggleDone()
        } label: {
            Image(systemName: set.isCompleted ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(set.isCompleted ? AnyShapeStyle(.moduleAccent) : AnyShapeStyle(.secondary))
                .font(.title3)
                .frame(maxWidth: .infinity, minHeight: layout == .tabs ? 44 : 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Set \(number)")
        .accessibilityValue(set.isCompleted ? "Done" : "Not done")
    }

    private func toggleDone() {
        let stored = set.figures
        let figures: SetFigures
        focusedField = nil
        entry.end(stored)
        if set.isCompleted {
            figures = filledTicks.untick(set.persistentModelID, stored: stored)
            if figures == stored { entry.unticked(placeholder: lastTime.placeholder) }
        } else {
            figures = entry.ticked(stored: stored, placeholder: lastTime.placeholder)
            filledTicks.tick(set.persistentModelID, from: stored, to: figures)
        }
        set.figures = figures
        set.isCompleted.toggle()
    }
}
