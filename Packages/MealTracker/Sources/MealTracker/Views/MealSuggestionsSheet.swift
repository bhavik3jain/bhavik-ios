import Core // Also stands in on macOS for the iOS-only SwiftUI API below.
import CoreData
import SwiftUI

/// Suggest Meals: something for each meal still open in a week, to
/// look over, swap and turn down before any of it is added.
struct MealSuggestionsSheet: View {
    let week: MealWeek
    let today: MealDay

    @Environment(\.dismiss) private var dismiss
    @Environment(\.moduleLayout) private var layout
    @Environment(\.managedObjectContext) private var context
    @Environment(\.mealsPersistentContainer) private var container
    @Environment(\.mealAdvisor) private var advisor
    @Environment(\.mealAdvisorEnabled) private var isAdvisorEnabled

    private var fetch = MealFetch()
    @State private var session = MealSuggestionSession()
    @State private var wish = ""
    /// Its own meals going in aren't somebody else's.
    @State private var isAdding = false
    @State private var couldNotAdd = false

    init(week: MealWeek, today: MealDay) {
        self.week = week
        self.today = today
    }

    var body: some View {
        let shelf = fetch.shelf
        let availability = advisor.availability(isEnabled: isAdvisorEnabled)
        let open = MealSuggestionEngine.openSlots(in: week, meals: shelf.meals, ideas: shelf.ideas, roster: shelf.roster, today: today)
        let accepted = session.draft.accepted
        SheetStack {
            ModuleForm {
                if let engine = session.engine {
                    if engine.hasNothing {
                        ContentUnavailableView(
                            "Nothing to Go On Yet",
                            systemImage: "fork.knife",
                            description: Text("Plan a week or two, or add some ideas, and suggestions come from those.")
                        )
                    } else if session.draft.rows.isEmpty {
                        ContentUnavailableView(
                            "Everything Is Planned",
                            systemImage: "checkmark.circle",
                            description: Text("There's no open meal left in this week.")
                        )
                    } else {
                        askSection(shelf, availability: availability, basis: engine.basis)
                        days
                        if let footnote = availability.footnote(usedModel: session.usedModel) {
                            Section {} footer: { Text(footnote) }
                        }
                    }
                }
            }
            // "Suggest Meals" was cut short between the two buttons.
            .navigationTitle("Suggestions")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add to Week") {
                        isAdding = true
                        if MealDesk(context: context, container: container).add(accepted, today: today) > 0 {
                            if accepted.contains(where: { !$0.prep.isEmpty }) { Task { await MealPrepReminders.askForPermission() } }
                            dismiss()
                        } else {
                            isAdding = false
                            couldNotAdd = true
                        }
                    }
                    .fontWeight(.semibold)
                    .disabled(accepted.isEmpty || session.isChoosing)
                    .accessibilityHint("Adds \(counted(accepted.count, "meal"))")
                }
            }
        }
        .alert("Nothing Was Added", isPresented: $couldNotAdd) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The meals couldn't be saved. Try again in a moment.")
        }
        // A week is long: at a form's usual height the Mac showed one day of it.
        .frame(minHeight: layout == .sidebar ? 640 : nil)
        .moduleTint()
        .onAppear {
            if !session.hasStarted { suggest(shelf, availability: availability) }
        }
        .onChange(of: open) {
            if !isAdding { withAnimation { session.keep(only: open) } }
        }
        .onDisappear { session.cancel() }
    }

    private func suggest(_ shelf: MealShelf, availability: MealAdvisorAvailability) {
        let canAsk = availability == .available
        withAnimation {
            session.suggest(
                from: MealSuggestionEngine(meals: shelf.meals, ideas: shelf.ideas, roster: shelf.roster, week: week, today: today),
                people: shelf.roster.people.map(\.name),
                wish: canAsk ? wish : "",
                advisor: canAsk ? advisor : nil
            )
        }
    }

    private func askSection(_ shelf: MealShelf, availability: MealAdvisorAvailability, basis: String) -> some View {
        Section {
            if availability == .available {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles")
                        .foregroundStyle(.moduleAccent)
                        .accessibilityHidden(true)
                    TextField("Anything in mind?", text: $wish, prompt: Text("Lighter, quick, something new"))
                        .labelsHidden()
                        .submitLabel(.go)
                        .onSubmit { suggest(shelf, availability: availability) }
                        .accessibilityLabel("Anything in mind?")
                    if !wish.isEmpty {
                        Button("Clear", systemImage: "xmark.circle.fill") { wish = "" }
                            .labelStyle(.iconOnly)
                            .foregroundStyle(LayoutColor(phone: Look.secondary, mac: .secondary))
                            .buttonStyle(.borderless)
                    }
                }
            }
            Button { suggest(shelf, availability: availability) } label: {
                // Not a `Label`, which at the largest sizes cut "Suggest" short.
                HStack(spacing: 8) {
                    Image(systemName: "arrow.clockwise")
                        .accessibilityHidden(true)
                    Text(session.isChoosing ? "Choosing…" : "Suggest Again")
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if session.isChoosing { ProgressView().controlSize(.small) }
                }
            }
            .buttonStyle(.borderless)
            .disabled(session.isChoosing)
        } footer: {
            Text(basis)
        }
    }

    private var days: some View {
        let rows = Dictionary(grouping: session.draft.rows, by: \.ref.day)
        return ForEach(rows.keys.sorted(), id: \.self) { day in
            Section(MealDayText.short(day)) {
                ForEach(rows[day] ?? []) { row in
                    MealSuggestionRow(row: row, choices: session.draft.choices(for: row.ref), session: session)
                    if row.isKept, let prep = row.candidate?.prep, !prep.isEmpty {
                        MealFlowLayout {
                            ForEach(prep) { step in
                                let isOn = !row.dropped.contains(step.id)
                                MealChip(title: "\(step.title) · \(step.timing.text())", symbol: isOn ? "bell" : "bell.slash", isOn: isOn) {
                                    withAnimation { session.toggle(step.id, row.ref) }
                                }
                            }
                        }
                        .accessibilityElement(children: .contain)
                        .accessibilityLabel("Prep for \(row.candidate?.title ?? "")")
                    }
                }
            }
        }
        .disabled(session.isChoosing)
        // They may be about to change.
        .opacity(session.isChoosing ? 0.5 : 1)
    }
}

/// One slot: whether it's wanted, what it would be and why, and the ways to
/// something else.
private struct MealSuggestionRow: View {
    let row: MealSuggestionDraft.Row
    let choices: [MealCandidate]
    let session: MealSuggestionSession

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.moduleLayout) private var moduleLayout

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
        layout {
            keepButton
            if !choices.isEmpty {
                HStack(spacing: typeSize.isAccessibilitySize ? 16 : 0) {
                    Button { withAnimation { session.swap(row.ref) } } label: {
                        icon("Swap", "arrow.triangle.2.circlepath")
                    }
                    .help("Another suggestion")
                    .accessibilityLabel("Another suggestion for \(slotName)")
                    Menu {
                        Section("Something Else") {
                            ForEach(choices) { choice in
                                Button { withAnimation { session.choose(choice, for: row.ref) } } label: {
                                    Text(choice.title)
                                    Text(choice.reason)
                                }
                            }
                        }
                    } label: {
                        icon("Something Else", "list.bullet")
                    }
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("Pick something else")
                    .accessibilityLabel("Something else for \(slotName)")
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .foregroundStyle(.moduleAccent)
            }
        }
    }

    /// Big enough to tap beside a row that does something else.
    private func icon(_ title: String, _ symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .frame(minWidth: moduleLayout.tapHeight(mac: 36), minHeight: 44)
            .contentShape(.rect)
    }

    private var slotName: String { "\(MealDayText.weekday(row.ref.day)) \(row.ref.slot.title.lowercased())" }
    private var notes: [String] { [row.slot.awayNote, row.slot.differentNote].compactMap { $0 } }

    private var keepButton: some View {
        Button { withAnimation { session.setKept(!row.isKept, row.ref) } } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: row.isKept ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(row.isKept ? AnyShapeStyle(.moduleAccent) : AnyShapeStyle(.secondary))
                    .imageScale(.large)
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.ref.slot.title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let candidate = row.candidate {
                        Text(candidate.title)
                            .fontWeight(.medium)
                            .foregroundStyle(row.isKept ? .primary : .secondary)
                        Text(row.reason)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Nothing you haven't had lately")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(notes, id: \.self) { note in
                        Label(note, systemImage: "info.circle")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(row.candidate == nil)
        // Not `accessibilityElement(children: .ignore)`, which leaves an element
        // that has lost the button's action.
        .accessibilityLabel(([slotName, row.candidate?.title ?? "Nothing you haven't had lately", row.candidate == nil ? nil : row.reason] + notes).compactMap { $0 }.joined(separator: ", "))
        .accessibilityValue(row.candidate == nil ? "" : row.isKept ? "Kept" : "Skipped")
        .accessibilityHint(row.candidate == nil ? "" : row.isKept ? "Skips it" : "Keeps it")
    }
}
