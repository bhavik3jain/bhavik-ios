import SwiftUI

/// The prep steps of a meal, an idea or a recipe, to add to, change and take
/// off: rows for a form's section, or for a card of a module's own.
public struct PrepStepList: View {
    @Binding private var steps: [PrepStep]
    private let isEditable: Bool
    private let warning: (PrepStep) -> String?

    @State private var editing: Editing?

    private struct Editing: Identifiable {
        let step: PrepStep
        let isNew: Bool
        var id: String { step.id }
    }

    /// - Parameter warning: why a step won't be heard, said under it.
    public init(steps: Binding<[PrepStep]>, isEditable: Bool = true, warning: @escaping (PrepStep) -> String? = { _ in nil }) {
        _steps = steps
        self.isEditable = isEditable
        self.warning = warning
    }

    public var body: some View {
        ForEach(steps) { step in
            HStack(spacing: 8) {
                Button { editing = Editing(step: step, isNew: false) } label: {
                    PrepStepLabel(step: step, warning: warning(step))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(!isEditable)
                .accessibilityHint(isEditable ? "Changes it" : "")
                if isEditable {
                    Button { withAnimation { steps.removeAll { $0.id == step.id } } } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(LayoutColor(phone: Look.secondary, mac: .secondary))
                            .frame(minWidth: 32, minHeight: 36)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.borderless)
                    .help("Remove this step")
                    .accessibilityLabel("Remove \(step.title)")
                }
            }
        }
        if isEditable {
            Menu {
                ForEach(PrepStep.presets) { preset in
                    Button { add(preset) } label: {
                        Text(preset.title)
                        Text(preset.timing.text())
                    }
                    .disabled(steps.contains { $0.isSame(as: preset) })
                }
                Divider()
                Button("Something Else", systemImage: "square.and.pencil") {
                    editing = Editing(step: PrepStep(.other, "", PrepStep.nightBefore), isNew: true)
                }
            } label: {
                // Not `.fixedSize()` on the menu: in a form's row its words went
                // and the row grew to half the screen.
                Label("Add Prep Step", systemImage: "plus")
                    .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                    .contentShape(.rect)
            }
            .menuOrder(.fixed)
            .buttonStyle(.borderless)
            .sheet(item: $editing) { editing in
                PrepStepEditor(step: editing.step, isNew: editing.isNew) { step in
                    withAnimation {
                        if let index = steps.firstIndex(where: { $0.id == step.id }) { steps[index] = step } else { steps.append(step) }
                    }
                }
            }
        }
    }

    private func add(_ preset: PrepStep) {
        withAnimation { steps.append(preset.copied()) }
    }
}

/// "Soak the beans", and when under it.
public struct PrepStepLabel: View {
    private let step: PrepStep
    private let warning: String?

    public init(step: PrepStep, warning: String? = nil) {
        self.step = step
        self.warning = warning
    }

    public var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 1) {
                Text(step.title)
                Text(step.timing.text())
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let warning {
                    Text(warning)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
        } icon: {
            Image(systemName: step.kind.symbolName)
        }
        .accessibilityElement(children: .combine)
    }
}

/// One step: what, and when.
struct PrepStepEditor: View {
    let isNew: Bool
    let save: (PrepStep) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var step: PrepStep
    /// Both kept, so switching over and back loses neither.
    @State private var isClock: Bool
    @State private var daysBefore: Int
    @State private var minute: Int
    @State private var before: Int

    init(step: PrepStep, isNew: Bool, save: @escaping (PrepStep) -> Void) {
        self.isNew = isNew
        self.save = save
        _step = State(initialValue: step)
        switch step.timing {
        case .clock(let days, let minute):
            (_isClock, _daysBefore, _minute, _before) = (State(initialValue: true), State(initialValue: days), State(initialValue: minute), State(initialValue: 120))
        case .before(let minutes):
            (_isClock, _daysBefore, _minute, _before) = (State(initialValue: false), State(initialValue: 1), State(initialValue: PrepStep.evening), State(initialValue: minutes))
        }
    }

    private var result: PrepStep {
        var step = step
        step.timing = isClock ? .clock(daysBefore: daysBefore, minute: minute) : .before(minutes: max(before, 5))
        return step
    }

    private var time: Binding<Date> {
        Binding { ClockTime.date(minute, on: .now) ?? .now } set: { minute = ClockTime.minute(of: $0) }
    }

    var body: some View {
        SheetStack {
            ModuleForm {
                Section("What") {
                    Picker("Kind", selection: $step.kind) {
                        ForEach(PrepStep.Kind.allCases, id: \.self) { kind in
                            Label(kind.title, systemImage: kind.symbolName).tag(kind)
                        }
                    }
                    TextField(step.kind == .other ? "What to do" : "What, if you like", text: $step.words)
                }
                Section {
                    Picker("When", selection: $isClock) {
                        Text("At a Time").tag(true)
                        Text("Before the Meal").tag(false)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    if isClock {
                        Picker("Day", selection: $daysBefore) {
                            ForEach(0...PrepStep.maximumDaysBefore, id: \.self) { days in
                                Text(days == 0 ? "The same day" : days == 1 ? "The day before" : "\(days) days before").tag(days)
                            }
                        }
                        DatePicker("Time", selection: time, displayedComponents: .hourAndMinute)
                    } else {
                        Stepper(value: hours, in: 0...(PrepStep.maximumMinutesBefore / 60)) { Text(counted(before / 60, "hour")) }
                        Stepper(value: minutes, in: 0...55, step: 5) { Text(counted(before % 60, "minute")) }
                    }
                } header: {
                    Text("When")
                } footer: {
                    Text("\(result.title): \(result.timing.text().prefix(1).lowercased() + result.timing.text().dropFirst()).")
                }
            }
            .navigationTitle(isNew ? "Add Prep Step" : "Prep Step")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isNew ? "Add" : "Done") {
                        save(result)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(step.isBlank)
                }
            }
        }
    }

    private var hours: Binding<Int> {
        Binding { before / 60 } set: { before = min($0 * 60 + before % 60, PrepStep.maximumMinutesBefore) }
    }

    private var minutes: Binding<Int> {
        Binding { before % 60 } set: { before = min(before / 60 * 60 + $0, PrepStep.maximumMinutesBefore) }
    }
}
