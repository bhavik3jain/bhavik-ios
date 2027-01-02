import Core // Also stands in on macOS for the iOS-only SwiftUI API below.
import CoreData
import SwiftUI

/// What to get ready for the meals coming up, each with a tick that stays on
/// this device, and whether this device will say so when it's time.
struct MealPrepRows: View {
    let tasks: [MealPrepTask]
    let now: Date
    let hearing: MealPrepReminders.Hearing
    let open: (MealSlotRef) -> Void
    let changed: () -> Void

    private var ticks: MealPrepTicks { .shared }
    @Environment(\.moduleLayout) private var layout
    @ScaledMetric(relativeTo: .body) private var ring: CGFloat = 22

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("To Prep")
                .font(layout == .sidebar ? .subheadline : .body)
                .fontWeight(.semibold)
                .accessibilityAddTraits(.isHeader)
            Spacer()
        }
        ForEach(tasks) { task in row(task) }
        if let notice = hearing.notice {
            VStack(alignment: .leading, spacing: 6) {
                Label(notice, systemImage: "bell.slash")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                MealHearingButton(hearing: hearing, changed: changed)
                    .font(.footnote)
            }
        }
    }

    private var late: Color { layout == .sidebar ? .orange : Look.red }

    private func row(_ task: MealPrepTask) -> some View {
        let isDone = task.isTicked(in: ticks.ticked)
        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            Button { withAnimation { ticks.toggle(task) } } label: {
                if layout == .sidebar {
                    Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isDone ? AnyShapeStyle(.moduleAccent) : AnyShapeStyle(.secondary))
                        .imageScale(.large)
                        .frame(minWidth: 32, minHeight: 36)
                        .contentShape(.rect)
                } else {
                    LookCheckMark(isDone: isDone)
                        .frame(width: ring, height: ring)
                        .frame(minWidth: 32, minHeight: 44, alignment: .leading)
                        .contentShape(.rect)
                        // A shape has no baseline: it sits on the title's first line.
                        .alignmentGuide(.firstTextBaseline) { [ring] in $0[VerticalAlignment.center] + ring * 0.27 }
                }
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(task.step.title)
            .accessibilityValue(isDone ? "Done" : "To do")
            Button { open(task.ref) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(task.step.title)
                        .strikethrough(isDone)
                        .foregroundStyle(isDone ? .secondary : .primary)
                    Text("\(Text(MealDayText.due(task.due, asOf: now)).foregroundStyle(task.due <= now && !isDone ? late : .secondary)) · \(task.mealTitle), \(MealDayText.weekday(task.ref.day)) \(task.slotTitle)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the meal")
        }
    }
}

/// "2 prep steps" under a meal. Not a `Label`, which in a list keeps its icon
/// a row's width from its words and starts the separator after it.
struct MealPrepCaption: View {
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Image(systemName: "bell").imageScale(.small).accessibilityHidden(true)
            Text(text)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

/// The way to being reminded after all.
struct MealHearingButton: View {
    let hearing: MealPrepReminders.Hearing
    let changed: () -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        switch hearing {
        case .on: EmptyView()
        case .notAsked:
            Button("Turn On Reminders") {
                Task {
                    await MealPrepReminders.askForPermission()
                    changed()
                }
            }
            .buttonStyle(.borderless)
        case .denied:
            if let url = SharedChangeNotifications.systemSettingsURL {
                Button("Open Settings") { openURL(url) }
                    .buttonStyle(.borderless)
            }
        case .switchedOff:
            Button("Turn On") {
                UserDefaults.standard.set(true, forKey: MealPrepReminders.enabledKey)
                Task {
                    await MealPrepReminders.askForPermission()
                    await MealPrepReminders.reschedule()
                    changed()
                }
            }
            .buttonStyle(.borderless)
        }
    }
}

/// When the household eats, which everyone shares, and whether this device
/// says when there's something to get ready, which nobody else sees.
struct MealTimesSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var context
    @Environment(\.mealsPersistentContainer) private var container

    private let isEditable: Bool
    private let original: MealTimes
    @State private var times: MealTimes
    @State private var hearing = MealPrepReminders.Hearing.on
    @AppStorage(MealPrepReminders.enabledKey) private var isOn = true

    init(household: MealHousehold, canEdit: Bool) {
        original = household.times
        isEditable = canEdit
        _times = State(initialValue: household.times)
    }

    var body: some View {
        SheetStack {
            ModuleForm {
                Section {
                    MealClockPicker(title: "Breakfast", minute: $times.breakfast)
                    MealClockPicker(title: "Lunch", minute: $times.lunch)
                    MealClockPicker(title: "Dinner", minute: $times.dinner)
                } header: {
                    Text("When You Eat")
                } footer: {
                    Text(isEditable
                        ? "For everyone in the household. A step like “3 hours before” counts back from these, and one meal can have a time of its own."
                        : "Shared with you · View only")
                }
                .disabled(!isEditable)
                Section {
                    Toggle("Prep Reminders", isOn: $isOn)
                    if isOn { MealHearingButton(hearing: hearing) { Task { await check() } } }
                } header: {
                    Text("This Device")
                } footer: {
                    Text(isOn ? hearing.notice ?? "Says when it’s time to thaw, soak or get something else ready." : "Only this device goes quiet. Everyone else’s still says so.")
                }
            }
            .navigationTitle("Times & Reminders")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(isEditable ? "Cancel" : "Close", role: .cancel) { dismiss() }
                }
                if isEditable {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            MealDesk(context: context, container: container).setTimes(times, over: original)
                            dismiss()
                        }
                        .fontWeight(.semibold)
                    }
                }
            }
            .interactiveDismissDisabled(times != original)
        }
        .moduleTint()
        .task { await check() }
        .onChange(of: isOn) {
            Task {
                if isOn { await MealPrepReminders.askForPermission() }
                await MealPrepReminders.reschedule()
                await check()
            }
        }
    }

    private func check() async { hearing = await MealPrepReminders.hearing() }
}

/// A time of day.
struct MealClockPicker: View {
    let title: String
    @Binding var minute: Int

    var body: some View {
        DatePicker(title, selection: Binding {
            ClockTime.date(minute, on: .now) ?? .now
        } set: {
            minute = ClockTime.minute(of: $0)
        }, displayedComponents: .hourAndMinute)
    }
}
