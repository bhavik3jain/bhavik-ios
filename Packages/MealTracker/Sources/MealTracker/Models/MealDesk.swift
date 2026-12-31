import Core
import CoreData
import Foundation

/// Everything that can be done to a plan. Each of these saves, and one that
/// changes nothing writes nothing: a save is an upload, and an iCloud alert to
/// whoever the plan is shared with.
@MainActor
struct MealDesk {
    let context: NSManagedObjectContext
    let container: NSPersistentCloudKitContainer?

    // MARK: - Meals

    /// Writes only what was changed in the editor. Writing back the rest would
    /// undo what somebody else changed while it was open.
    func apply(_ draft: MealSlotDraft, over original: MealSlotDraft, asOf now: Date = .now) {
        guard draft != original, draft.problem == nil else { return }
        let entries = objects(SharedMealEntry.fetchRequest())
        for line in original.lines where !draft.lines.contains(where: { $0.id == line.id }) {
            delete(line.mealID.flatMap { entries[$0] })
        }

        let ideas = objects(SharedMealIdea.fetchRequest()).values.compactMap(MealIdea.init)
        let used = Set(draft.lines.flatMap(\.eaters).map(\.key))
        for eater in draft.newPeople where used.contains(eater.key) {
            insertPerson(eater, asOf: now)
        }

        // Those already in the slot keep the order they have; a new one goes last.
        var order = draft.lines.compactMap { $0.mealID.flatMap { entries[$0] } }.map(\.sortOrder).max() ?? 0
        for line in draft.lines {
            if let mealID = line.mealID {
                // Gone meanwhile: somebody else took it off, and typing over it
                // doesn't bring it back.
                guard let entry = entries[mealID], isEditable(entry) else { continue }
                guard !line.isBlank else { delete(entry); continue }
                guard let before = original.lines.first(where: { $0.id == line.id }), before != line else { continue }
                if line.state != before.state { entry.state = line.state }
                if line.savedTitle != before.savedTitle { entry.title = line.savedTitle }
                if line.eaters.map(\.key) != before.eaters.map(\.key) { entry.eaters = line.eaters }
                if line.notes != before.notes { entry.notes = line.notes.trimmingCharacters(in: .whitespacesAndNewlines) }
            } else if !line.isBlank {
                order += 1
                let entry = SharedMealEntry(day: draft.ref.day, slot: draft.ref.slot, planner: planner(), asOf: now)
                entry.state = line.state
                entry.title = line.savedTitle
                entry.eaters = line.eaters
                entry.notes = line.notes.trimmingCharacters(in: .whitespacesAndNewlines)
                entry.sortOrder = order
                keepID(of: entry)
            }
            if line.addsIdea, !line.savedTitle.isEmpty, ideas.idea(for: line.savedTitle) == nil {
                insertIdeas([MealIdeaDraft(title: line.savedTitle)], asOf: now)
            }
        }
        save()
    }

    /// Not at home or not decided, straight from the week, for a slot with
    /// nothing in it.
    func mark(_ ref: MealSlotRef, as state: MealState, asOf now: Date = .now) {
        guard state != .planned, meals(in: ref).isEmpty else { return }
        let entry = SharedMealEntry(day: ref.day, slot: ref.slot, planner: planner(), asOf: now)
        entry.state = state
        entry.sortOrder = 1
        keepID(of: entry)
        save()
    }

    /// Takes everything out of the slot that this person may.
    func clear(_ ref: MealSlotRef) {
        meals(in: ref).forEach { delete($0) }
        save()
    }

    func copyWeek(into week: MealWeek, today: MealDay, asOf now: Date = .now) {
        let meals = objects(SharedMealEntry.fetchRequest()).values.compactMap(PlannedMeal.init)
        let roster = MealRoster(objects(SharedMealPerson.fetchRequest()).values.compactMap(MealPerson.init))
        let copies = MealCopy.plan(into: week, meals: meals, roster: roster, today: today)
        guard !copies.isEmpty else { return }
        let planner = planner()
        for copy in copies {
            let entry = SharedMealEntry(day: copy.ref.day, slot: copy.ref.slot, planner: planner, asOf: now)
            entry.title = copy.title
            entry.state = copy.state
            entry.eaters = copy.eaters
            entry.notes = copy.notes
            entry.sortOrder = copy.sortOrder
            keepID(of: entry)
        }
        save()
    }

    // MARK: - People

    func addPerson(_ name: String, asOf now: Date = .now) {
        guard let name = MealText.trimmed(name) else { return }
        let isThere = planner().people?.contains { !$0.isGone && MealText.folded($0.name) == MealText.folded(name) } ?? false
        if !isThere { insertPerson(MealEater(key: UUID().uuidString, name: name), asOf: now) }
        save()
    }

    func rename(_ person: SharedMealPerson, to name: String) {
        guard isEditable(person), let name = MealText.trimmed(name), person.name != name else { return }
        person.name = name
        save()
    }

    /// `onMove`, over the people as they're listed. Only the ones whose place
    /// changed are written.
    func reorder(_ people: [SharedMealPerson], from source: IndexSet, to destination: Int) {
        guard people.allSatisfy(isEditable) else { return }
        var moved = source.map { people[$0] }
        moved = people[..<destination].filter { !moved.contains($0) } + moved + people[destination...].filter { !moved.contains($0) }
        guard moved != people else { return }
        for (index, person) in moved.enumerated() where person.sortOrder != Double(index + 1) {
            person.sortOrder = Double(index + 1)
        }
        save()
    }

    /// Takes someone off the household. What they had stays in the weeks gone
    /// by, under the name they have now; what was planned only for them from
    /// today on goes with them.
    func remove(_ person: SharedMealPerson, today: MealDay) {
        guard isEditable(person) else { return }
        let key = person.personKey
        let staying = Set(objects(SharedMealPerson.fetchRequest()).values.map(\.personKey)).subtracting([key])
        for entry in objects(SharedMealEntry.fetchRequest()).values where isEditable(entry) {
            var eaters = entry.eaters
            guard let index = eaters.firstIndex(where: { $0.key == key }), let day = entry.day else { continue }
            if day >= today, staying.isDisjoint(with: eaters.map(\.key)) {
                context.delete(entry)
            } else if eaters[index].name != person.name {
                // Renamed since that meal was planned.
                eaters[index].name = person.name
                entry.eaters = eaters
            }
        }
        context.delete(person)
        save()
    }

    // MARK: - Ideas

    /// Adds each one that isn't there already; returns how many were.
    @discardableResult
    func addIdeas(_ drafts: [MealIdeaDraft], asOf now: Date = .now) -> Int {
        let count = insertIdeas(drafts, asOf: now)
        save()
        return count
    }

    func apply(_ draft: MealIdeaDraft, over original: MealIdeaDraft, to idea: SharedMealIdea) {
        guard isEditable(idea), let title = MealText.trimmed(draft.title) else { return }
        func write(_ field: KeyPath<MealIdeaDraft, String>, _ attribute: ReferenceWritableKeyPath<SharedMealIdea, String>) {
            let value = draft[keyPath: field].trimmingCharacters(in: .whitespacesAndNewlines)
            if draft[keyPath: field] != original[keyPath: field], idea[keyPath: attribute] != value { idea[keyPath: attribute] = value }
        }
        if draft.title != original.title, idea.title != title { idea.title = title }
        write(\.category, \.category)
        write(\.group, \.group)
        write(\.link, \.link)
        write(\.notes, \.notes)
        if draft.variants != original.variants { idea.variants = draft.variants }
        save()
    }

    func delete(_ idea: SharedMealIdea) {
        guard isEditable(idea) else { return }
        context.delete(idea)
        save()
    }

    // MARK: - Pieces

    func isEditable(_ object: NSManagedObject) -> Bool {
        !object.isGone && canEdit(object, in: container)
    }

    private func planner() -> SharedMealPlanner {
        MealPlannerResolver.forWriting(in: context, container: container)
    }

    private func meals(in ref: MealSlotRef) -> [SharedMealEntry] {
        objects(SharedMealEntry.fetchRequest(predicate: NSPredicate(format: "dayKey == %@", ref.day.key))).values
            .filter { $0.slot == ref.slot }
    }

    private func delete(_ entry: SharedMealEntry?) {
        guard let entry, isEditable(entry) else { return }
        context.delete(entry)
    }

    private func insertPerson(_ eater: MealEater, asOf now: Date) {
        let planner = planner()
        let last = planner.people?.filter { !$0.isGone }.map(\.sortOrder).max() ?? 0
        let person = SharedMealPerson(name: eater.name, key: eater.key, planner: planner, asOf: now)
        person.sortOrder = last + 1
        keepID(of: person)
    }

    @discardableResult
    private func insertIdeas(_ drafts: [MealIdeaDraft], asOf now: Date) -> Int {
        let existing = objects(SharedMealIdea.fetchRequest()).values
        var seen = Set(existing.map { MealText.squeezed($0.title) })
        var order = existing.map(\.sortOrder).max() ?? 0
        let new = drafts.filter { $0.canSave && seen.insert(MealText.squeezed($0.title)).inserted }
        guard !new.isEmpty else { return 0 }
        let planner = planner()
        for draft in new {
            order += 1
            let idea = SharedMealIdea(title: MealText.trimmed(draft.title) ?? "", planner: planner, asOf: now)
            idea.category = MealText.trimmed(draft.category) ?? ""
            idea.group = MealText.trimmed(draft.group) ?? ""
            idea.variants = draft.variants
            idea.link = MealText.trimmed(draft.link) ?? ""
            idea.notes = MealText.trimmed(draft.notes) ?? ""
            idea.sortOrder = order
            keepID(of: idea)
        }
        return new.count
    }

    /// A row is known by its URI, which would otherwise change on save.
    private func keepID(of object: NSManagedObject) {
        try? context.obtainPermanentIDs(for: [object])
    }

    /// Everything there still is, by URI.
    private func objects<Object: NSManagedObject>(_ request: NSFetchRequest<Object>) -> [String: Object] {
        let alive = ((try? context.fetch(request)) ?? []).filter { !$0.isGone }
        return Dictionary(alive.map { ($0.uri, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private func save() { try? context.saveIfNeeded() }
}
