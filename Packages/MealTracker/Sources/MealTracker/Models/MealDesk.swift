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
        let name = MealText.trimmed(draft.name) ?? ""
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
                if line.savedPrep != before.savedPrep { entry.prep = line.savedPrep }
            } else if !line.isBlank {
                order += 1
                let entry = SharedMealEntry(draft.ref, planner: planner(), asOf: now)
                entry.slotName = name
                entry.time = draft.time
                entry.prep = line.savedPrep
                entry.state = line.state
                entry.title = line.savedTitle
                entry.eaters = line.eaters
                entry.notes = line.notes.trimmingCharacters(in: .whitespacesAndNewlines)
                entry.sortOrder = order
                keepID(of: entry)
            }
            if line.addsIdea, !line.savedTitle.isEmpty, ideas.idea(for: line.savedTitle) == nil {
                insertIdeas([MealIdeaDraft(title: line.savedTitle, prep: line.savedPrep.map { $0.copied() })], asOf: now)
            }
        }
        // About the whole meal, so on every part of it.
        let isRenamed = draft.ref.slot == .extra && draft.name != original.name
        if isRenamed || draft.time != original.time {
            for entry in meals(in: draft.ref) where isEditable(entry) {
                if isRenamed, entry.slotName != name { entry.slotName = name }
                if draft.time != original.time, entry.time != draft.time { entry.time = draft.time }
            }
        }
        if draft.move.isMove { relocate(draft.move, keepsTime: draft.time != original.time) }
        save()
    }

    /// Puts a meal on another day or in another meal of the day, from the week.
    /// What's there already comes back in its place.
    func move(_ move: MealMove) {
        guard move.isMove else { return }
        relocate(move)
        save()
    }

    /// All of it or none: half of a swap would leave two dinners on one day.
    ///
    /// - Parameter keepsTime: someone has just set the time. Otherwise a time
    ///   belongs to where it was set, except that a dinner moved to another
    ///   day is still at eight.
    private func relocate(_ move: MealMove, keepsTime: Bool = false) {
        let (from, to) = (move.from, move.to)
        let (moving, there) = (meals(in: from), meals(in: to))
        guard !moving.isEmpty, (moving + there).allSatisfy(isEditable) else { return }
        func plan(_ ref: MealSlotRef, _ entries: [SharedMealEntry]) -> MealSlotPlan {
            MealSlotPlan(ref, meals: entries.compactMap(PlannedMeal.init), roster: MealRoster())
        }
        let (old, new) = (plan(from, moving), plan(to, there))
        let time = keepsTime || (there.isEmpty && from.slot == to.slot) ? old.time : new.time
        let name = to.slot == .extra ? (there.isEmpty ? old.name : new.name) : ""
        for entry in moving { entry.move(to: to, name: name, time: time) }
        for entry in there { entry.move(to: from, name: from.slot == .extra ? old.name : "", time: old.time) }
    }

    /// When the household eats. Only what was changed is written.
    func setTimes(_ times: MealTimes, over original: MealTimes) {
        guard times != original else { return }
        let planner = planner()
        if times.breakfast != original.breakfast { planner.breakfastMinute = times.breakfast }
        if times.lunch != original.lunch { planner.lunchMinute = times.lunch }
        if times.dinner != original.dinner { planner.dinnerMinute = times.dinner }
        save()
    }

    /// Not at home or not decided, straight from the week, for a slot with
    /// nothing in it.
    func mark(_ ref: MealSlotRef, as state: MealState, asOf now: Date = .now) {
        guard state != .planned, meals(in: ref).isEmpty else { return }
        let entry = SharedMealEntry(ref, planner: planner(), asOf: now)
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
            let entry = SharedMealEntry(copy.ref, planner: planner, asOf: now)
            entry.slotName = copy.slotName
            entry.time = copy.time
            entry.prep = copy.prep
            entry.title = copy.title
            entry.state = copy.state
            entry.eaters = copy.eaters
            entry.notes = copy.notes
            entry.sortOrder = copy.sortOrder
            keepID(of: entry)
        }
        save()
    }

    /// Suggest Meals' Add to Week: the ones that were kept, in one save, into
    /// the household. A slot somebody filled while they were being looked over
    /// is left as it is, and so is a day that's gone. Returns how many went in.
    @discardableResult
    func add(_ suggestions: [MealAcceptance], today: MealDay, asOf now: Date = .now) -> Int {
        let entries = objects(SharedMealEntry.fetchRequest())
        var meals = entries.values.compactMap(PlannedMeal.init)
        let roster = MealRoster(objects(SharedMealPerson.fetchRequest()).values.compactMap(MealPerson.init))
        // Only the household's: with none this person may write in, `planner()`
        // would start one nobody else sees.
        let household = MealHousehold(in: context, container: container, isWriting: true)
        guard household.home != nil || household.planners.isEmpty else { return 0 }
        var home = household.home
        var count = 0
        for suggestion in suggestions where suggestion.ref.day >= today {
            guard let title = MealText.trimmed(suggestion.title) else { continue }
            let plan = MealSlotPlan(suggestion.ref, meals: meals, roster: roster)
            guard plan.isOpen else { continue }
            // "Not decided" becomes the meal: beside it, the slot would have
            // said both. One in a second plan of this person's own makes way
            // for the household's instead, or nobody else would see the meal.
            let undecided = plan.meals.filter(\.eaters.isEmpty).compactMap { entries[$0.id] }
            guard undecided.allSatisfy(isEditable) else { continue }
            let entry = undecided.first { $0.planner == nil || $0.planner == home }
            undecided.filter { $0 != entry && MealText.trimmed($0.notes) == nil }.forEach(context.delete)
            if let entry {
                entry.title = title
                entry.state = .planned
                entry.prep = suggestion.prep.map { $0.copied() }
            } else {
                let planner = home ?? planner()
                home = planner
                let entry = SharedMealEntry(suggestion.ref, planner: planner, asOf: now)
                entry.title = title
                entry.prep = suggestion.prep.map { $0.copied() }
                entry.state = .planned
                entry.sortOrder = 1
                keepID(of: entry)
            }
            // Two for one slot would both have found it empty.
            meals.removeAll { $0.ref == suggestion.ref && $0.eaters.isEmpty }
            meals.append(PlannedMeal(id: suggestion.ref.id, day: suggestion.ref.day, slot: suggestion.ref.slot, title: title))
            count += 1
        }
        guard count > 0 else { return 0 }
        do {
            try context.saveIfNeeded()
            return count
        } catch {
            context.rollback()
            return 0
        }
    }

    // MARK: - The household

    func renameHousehold(to name: String) {
        guard let name = MealText.trimmed(name) else { return }
        // Before anything's planned there's none to name yet.
        let planner = planner()
        if planner.name != name { planner.name = name }
        save()
    }

    /// Brings this person's other plans into the household: the people it
    /// doesn't have, the ideas, and the meals that aren't there already, in one
    /// save. Returns what was added, nil when it couldn't be.
    ///
    /// Theirs are left as they were when they joined someone else's household.
    /// When both are their own and both on screen, they're moved instead.
    @discardableResult
    func bringInOtherPlans(asOf now: Date = .now) -> MealBringIn? {
        let household = MealHousehold(in: context, container: container, isWriting: true)
        guard household.canBringIn, let home = household.home, let bringIn = household.bringIn else { return nil }
        for eater in bringIn.people { insertPerson(eater, in: home, asOf: now) }
        insert(bringIn.ideas.map { MealIdeaDraft($0) }, in: home, after: home.ideas?.map(\.sortOrder).max() ?? 0, asOf: now)
        for meal in bringIn.meals {
            let entry = SharedMealEntry(meal.ref, planner: home, asOf: now)
            entry.slotName = meal.slotName
            entry.time = meal.time
            entry.prep = meal.prep
            entry.title = meal.title
            entry.state = meal.state
            entry.eaters = meal.eaters
            entry.notes = meal.notes
            entry.sortOrder = meal.sortOrder
            keepID(of: entry)
        }
        if household.bringsInByMoving {
            for planner in household.outside {
                // Not a meal whose day can't be read, which wasn't brought.
                (planner.entries ?? []).filter { $0.day != nil }.forEach(context.delete)
                (planner.people ?? []).forEach(context.delete)
                (planner.ideas ?? []).forEach(context.delete)
            }
        }
        do {
            try context.saveIfNeeded()
            return bringIn
        } catch {
            // Half of it left behind would go out with the next save.
            context.rollback()
            return nil
        }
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
        if draft.prep.written != original.prep.written { idea.prep = draft.prep.written }
        if draft.recipeKey != original.recipeKey, idea.recipeKey != draft.recipeKey { idea.recipeKey = draft.recipeKey }
        write(\.recipeName, \.recipeName)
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
            .filter { $0.ref == ref }
    }

    private func delete(_ entry: SharedMealEntry?) {
        guard let entry, isEditable(entry) else { return }
        context.delete(entry)
    }

    private func insertPerson(_ eater: MealEater, in planner: SharedMealPlanner? = nil, asOf now: Date) {
        let planner = planner ?? self.planner()
        let last = planner.people?.filter { !$0.isGone }.map(\.sortOrder).max() ?? 0
        let person = SharedMealPerson(name: eater.name, key: eater.key, planner: planner, asOf: now)
        person.sortOrder = last + 1
        keepID(of: person)
    }

    @discardableResult
    private func insertIdeas(_ drafts: [MealIdeaDraft], asOf now: Date) -> Int {
        let existing = objects(SharedMealIdea.fetchRequest()).values
        var seen = Set(existing.map { MealText.squeezed($0.title) })
        let order = existing.map(\.sortOrder).max() ?? 0
        let new = drafts.filter { $0.canSave && seen.insert(MealText.squeezed($0.title)).inserted }
        guard !new.isEmpty else { return 0 }
        insert(new, in: planner(), after: order, asOf: now)
        return new.count
    }

    private func insert(_ drafts: [MealIdeaDraft], in planner: SharedMealPlanner, after last: Double, asOf now: Date) {
        var order = last
        for draft in drafts {
            order += 1
            let idea = SharedMealIdea(title: MealText.trimmed(draft.title) ?? "", planner: planner, asOf: now)
            idea.category = MealText.trimmed(draft.category) ?? ""
            idea.group = MealText.trimmed(draft.group) ?? ""
            idea.variants = draft.variants
            idea.link = MealText.trimmed(draft.link) ?? ""
            idea.notes = MealText.trimmed(draft.notes) ?? ""
            idea.prep = draft.prep.written
            idea.recipeKey = draft.recipeKey
            idea.recipeName = MealText.trimmed(draft.recipeName) ?? ""
            idea.sortOrder = order
            keepID(of: idea)
        }
    }

    /// A row is known by its URI, which would otherwise change on save.
    private func keepID(of object: NSManagedObject) {
        try? context.obtainPermanentIDs(for: [object])
    }

    /// Everything on screen there still is, by URI. Not what's in a plan of
    /// this person's own that the household leaves out: an idea they had there
    /// was never added to the shared one, and a slot they'd filled couldn't be
    /// marked.
    private func objects<Object: MealPlanPart>(_ request: NSFetchRequest<Object>) -> [String: Object] {
        let household = MealHousehold(in: context, container: container)
        let alive = ((try? context.fetch(request)) ?? []).filter { !$0.isGone && household.shows($0.planner) }
        return Dictionary(alive.map { ($0.uri, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private func save() { try? context.saveIfNeeded() }
}
