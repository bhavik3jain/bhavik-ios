import Core
import SwiftUI

/// Which day it's being cooked, and so which evening to be told to start.
struct NightBeforeSheet: View {
    @ObservedObject var recipe: SharedRecipe
    /// What needs starting, in the note's own words.
    let words: [String]

    @Environment(\.dismiss) private var dismiss
    @State private var day: Date
    @State private var isDenied = false
    @State private var isFull = false

    private var store: NightBeforeStore { .shared }

    init(recipe: SharedRecipe, words: [String]) {
        self.recipe = recipe
        self.words = words
        let current = NightBeforeStore.shared.reminder(forRecipe: recipe.uri)?.cookingDay()
        _day = State(initialValue: current ?? NightBefore.defaultDay())
    }

    var body: some View {
        // Deleted by a partner while this was open: see `isGone`.
        if !recipe.isGone { content }
    }

    private var content: some View {
        let hasTime = NightBefore.canRemind(cookingOn: day)
        let existing = store.reminder(forRecipe: recipe.uri)
        return SheetStack {
            ModuleForm {
                Section {
                    DatePicker("Cooking it on", selection: $day, in: Calendar.current.startOfDay(for: .now)..., displayedComponents: .date)
                } footer: {
                    Text(NightBefore.explanation(cookingOn: day))
                }
                Section("What to start") {
                    ForEach(Array(words.enumerated()), id: \.offset) { _, line in
                        Text(verbatim: line)
                    }
                }
                if isDenied {
                    Section {
                        Label("Notifications are off for Multitrack. Turn them on in Settings, or this reminder won’t be heard.", systemImage: "bell.slash")
                            .foregroundStyle(.secondary)
                    }
                }
                if isFull {
                    Section {
                        Label("\(counted(NightBeforeStore.maximumReminders, "recipe")) already have a reminder. Cancel one of those first.", systemImage: "moon.zzz")
                            .foregroundStyle(.secondary)
                    }
                }
                if existing != nil {
                    Section {
                        Button("Cancel Reminder", role: .destructive) {
                            store.cancel(recipe: recipe.uri)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(recipe.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Remind Me") { Task { await set() } }
                        .fontWeight(.semibold)
                        .disabled(!hasTime)
                }
            }
        }
        .moduleTint()
        .presentationDetents([.medium, .large])
        .task { isDenied = await SharedChangeNotifications.isDenied() }
    }

    private func set() async {
        guard store.hasRoom(forRecipe: recipe.uri) else { return isFull = true }
        // Asked here, where it's plain what for. Refused, the reminder is still
        // kept: turning notifications on later is enough to make it work.
        let isAllowed = await SharedChangeNotifications.requestAuthorization()
        guard !recipe.isGone, store.set(NightBeforeReminder(
            recipeURI: recipe.uri, recipeName: recipe.displayName, cookingOn: day, words: words.joined(separator: "\n"), recipeKey: recipe.linkKey
        )) else { return }
        if isAllowed { dismiss() } else { isDenied = true }
    }
}
