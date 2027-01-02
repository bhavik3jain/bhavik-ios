#if DEBUG
import Core
import CoreData
import Foundation

/// `-MealAdvisorProbe YES` (Debug): Suggest Meals with no screen, on the
/// seeded household: what the engine picks for next week, the brief the model
/// reads, what it answered and what survived checking, then the same with a
/// wish. Only in-memory stores (see `BhavikApp.init`), like Trips' and
/// Finance's probes. `-MealAdvisorStub YES` uses the stub;
/// `-MealAdvisorProbeQuit YES` quits after.
public enum MealAdvisorProbe {
    public static var isRequested: Bool { UserDefaults.standard.bool(forKey: "MealAdvisorProbe") }

    @MainActor
    public static func start(context: NSManagedObjectContext, container: NSPersistentCloudKitContainer?) {
        let advisor: any MealAdvising = StubMealAdvisor.isRequested ? StubMealAdvisor() : MealAdvisors.makeDefault()
        var model = "no Foundation Models on this system"
        if #available(iOS 26.0, macOS 26.0, *) { model = FoundationModelsMealAdvisor.modelDescription }
        Task { @MainActor in
            await run(context: context, container: container, advisor: advisor, modelDescription: model) { line in
                print(line)
                fflush(stdout)
            }
            print("MealAdvisorProbe: done")
            fflush(stdout)
            if UserDefaults.standard.bool(forKey: "MealAdvisorProbeQuit") { exit(0) }
        }
    }

    /// The tests run this against the stub, so the probe can't rot.
    @MainActor
    static func run(
        context: NSManagedObjectContext,
        container: NSPersistentCloudKitContainer?,
        advisor: any MealAdvising,
        modelDescription: String = "",
        asOf now: Date = .now,
        calendar: Calendar = .current,
        say: (String) -> Void
    ) async {
        say("MealAdvisorProbe: advisor \(type(of: advisor)), availability \(advisor.availability)")
        if !modelDescription.isEmpty { say("MealAdvisorProbe: model \(modelDescription)") }
        MealDebugSeed.run(context: context, container: container, asOf: now, calendar: calendar)
        let meals = ((try? context.fetch(SharedMealEntry.fetchRequest())) ?? []).compactMap(PlannedMeal.init)
        let ideas = ((try? context.fetch(SharedMealIdea.fetchRequest())) ?? []).compactMap(MealIdea.init)
        let roster = MealRoster(((try? context.fetch(SharedMealPerson.fetchRequest())) ?? []).compactMap(MealPerson.init))
        let today = MealDay(now, in: calendar)
        let current = MealWeek(containing: today)

        for (week, name) in [(current, "This week"), (current.next, "Next week")] {
            let engine = MealSuggestionEngine(meals: meals, ideas: ideas, roster: roster, week: week, today: today)
            say("")
            say("== \(name), \(week.id): \(counted(engine.open.count, "open slot")). \(engine.basis) ==")
            for slot in engine.suggest() {
                say("\(title(slot.ref)): \(slot.pick.map { "\($0.title) — \($0.reason)" } ?? "nothing")")
                [slot.awayNote, slot.differentNote].compactMap { $0 }.forEach { say("    note: \($0)") }
                let others = slot.candidates.filter { $0.id != slot.pick?.id }.prefix(4).map(\.title)
                say("    or: \(others.joined(separator: ", "))")
            }
        }

        let engine = MealSuggestionEngine(meals: meals, ideas: ideas, roster: roster, week: current.next, today: today)
        for wish in ["", "lighter and quick"] {
            let asked = ContinuousClock.now
            let wanted = await engine.wanted(wish, by: advisor)
            let slots = engine.suggest(wanted: wanted).filter { $0.awayNote == nil }
            let brief = MealSuggestionBrief(slots: slots, wish: wish, people: roster.people.map(\.name))
            say("")
            say("######## Next week\(wish.isEmpty ? "" : ", asking for \"\(wish)\"") ########")
            if !wish.isEmpty {
                say("suits it, after \(ContinuousClock.now - asked): \(engine.choices.filter { wanted.contains($0.id) }.map(\.title).joined(separator: ", "))")
            }
            say(brief.prompt(maxTokens: MealSuggestionBrief.promptBudget(contextSize: 4_096)))
            if #available(iOS 26.0, macOS 26.0, *), advisor is FoundationModelsMealAdvisor {
                say("what the model is sent: \(await FoundationModelsMealAdvisor.fittedPromptReport(for: brief))")
            }
            say("")
            let started = ContinuousClock.now
            do {
                let picks = try await advisor.choose(from: brief)
                say("== \(counted(picks.count, "pick")) after \(ContinuousClock.now - started) ==")
                let checked = brief.check(picks)
                for pick in picks {
                    let slot = brief.slots.first { $0.number == pick.slot }
                    let kept = slot.flatMap { checked[$0.ref] }
                    let option = slot?.options.first { $0.number == pick.meal }
                    let verdict = kept == nil || option?.candidate.id != kept?.candidate.id ? "dropped" : kept?.reason == nil ? "kept, own words dropped" : "kept"
                    say("slot \(pick.slot) → \(pick.meal) \(option?.candidate.title ?? "(not in that slot)") [\(verdict)]: \(pick.why)")
                }
                say("")
                say("== What's shown ==")
                for row in MealSuggestionDraft(slots, picks: checked).rows {
                    say("\(title(row.ref)): \(row.candidate?.title ?? "nothing") — \(row.reason) [\(row.words != nil ? "model" : "engine")]")
                }
            } catch {
                say("failed after \(ContinuousClock.now - started): \(error). The sheet would show the engine's picks.")
            }
        }
    }

    private static func title(_ ref: MealSlotRef) -> String { "\(ref.day.key) \(ref.slot.rawValue)" }
}
#endif
