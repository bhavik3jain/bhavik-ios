import Core
import Foundation
import Testing
import UserNotifications
@testable import RecipeTracker

private let start = Date(timeIntervalSince1970: 1_780_000_000)

/// Defaults of a test's own: tests run side by side, and one shared suite had
/// each reading the others' timers.
private func freshDefaults() -> UserDefaults {
    let name = "RecipeTests-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defaults.removePersistentDomain(forName: name)
    return defaults
}

private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    calendar.locale = Locale(identifier: "en_US")
    return calendar
}()

private func date(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
}

private let dish = RecipeNote.parse("Pan:\n* Oil\n* Simmer for 3-4 mins\n\nBowl:\n* Salt\n* Honey\n\nFinal:\n* Add bowl to pan\n* Toss")

private func timer(_ time: RecipeTime = RecipeTime(minSeconds: 180, maxSeconds: 240), recipe: String = "r", line: Int = 2, at date: Date = start) -> CookTimer {
    CookTimer(
        recipeURI: recipe, recipeName: "Toast", place: CookTimerPlace(way: "w", line: line, mark: 0).string,
        lineText: "Simmer for 3-4 mins", label: "3-4 mins", time: time, startedAt: date
    )
}

// MARK: - One line at a time

@Test func cookingGoesThroughThePartsInOrder() {
    let plan = CookPlan(dish)
    #expect(plan.parts.map(\.title) == ["Pan", "Bowl", "Final"])
    #expect(plan.steps.map(\.line.text) == ["Oil", "Simmer for 3-4 mins", "Salt", "Honey", "Add bowl to pan", "Toss"])
    #expect(plan.parts.map(\.steps) == [0..<2, 2..<4, 4..<6])
    #expect(plan.parts.map(\.place) == [.pan, .bowl, nil], "Two pans side by side in the switcher say nothing")
    #expect(plan.parts.map(\.goesInto) == [nil, "Pan", nil])

    var position = CookPosition()
    #expect(position.isFirst(in: plan))
    position.back(in: plan)
    #expect(position.step == 0)
    for _ in 0..<9 { position.next(in: plan) }
    #expect(position.step == 5)
    #expect(position.isLast(in: plan))
}

@Test func goingOverToTheBowlAndBackLandsWhereItWasLeft() {
    let plan = CookPlan(dish)
    var position = CookPosition()
    position.next(in: plan)
    position.go(toPart: 1, in: plan)
    #expect(position.step == 2)
    position.next(in: plan)
    position.go(toPart: 0, in: plan)
    #expect(position.step == 1, "The simmering line, not the oil")
    position.go(toPart: 1, in: plan)
    #expect(position.step == 3)
    #expect(position.finishedParts(in: plan) == [0, 1])
    position.go(toPart: 9, in: plan)
    #expect(position.step == 3)
}

@Test func theBowlIsOfferedWhileThePanSimmers() {
    let plan = CookPlan(dish)
    #expect(plan.meanwhile(at: 1, finished: [])?.title == "Bowl")
    #expect(plan.meanwhile(at: 1, finished: [1]) == nil, "Not once it's been done")
    #expect(plan.meanwhile(at: 2, finished: []) == nil, "Nor from the bowl itself")
    #expect(plan.meanwhile(at: 4, finished: []) == nil, "Nor after it has gone in")
    #expect(CookPlan(RecipeNote.parse("Pan:\n* fry 3 mins\n\nBowl:\n* salt")).meanwhile(at: 0, finished: []) == nil, "The note never said the two meet")
    #expect(CookPlan.whileIt("Mix and let simmer for 3 mins") == "while it simmers")
    #expect(CookPlan.whileIt("cook for 8 minutes") == "while it cooks")
}

@Test func webAddressesAreNotSteps() {
    #expect(CookPlan(RecipeNote.parse("https://example.com/a\n\n* bread")).steps.map(\.line.text) == ["bread"])
    let none = CookPlan(RecipeNote.parse("https://example.com/a"))
    #expect(none.isEmpty)
    var position = CookPosition()
    position.next(in: none)
    #expect(position.step == 0)
    #expect(CookPlan(dish).step(forLine: 2) == 1)
    #expect(CookPlan(dish).step(forLine: 99) == nil)
}

// MARK: - Where they were

@MainActor
@Test func cookingModeOpensWhereItWasLeft() {
    let defaults = freshDefaults()
    let plan = CookPlan(dish)
    let progress = CookProgress(defaults: defaults, asOf: start)
    #expect(progress.position(way: "a", in: plan, asOf: start) == nil)

    var position = CookPosition()
    position.go(to: 3, in: plan)
    progress.save(position, way: "a", in: plan, asOf: start)
    #expect(progress.position(way: "b", in: plan, asOf: start) == nil, "Another way is another dinner")

    // After a relaunch, and with the note edited above the line.
    let reopened = CookProgress(defaults: defaults, asOf: start.addingTimeInterval(3_600))
    #expect(reopened.position(way: "a", in: plan, asOf: start.addingTimeInterval(3_600)) == position)
    let edited = CookPlan(RecipeNote.parse("Pan:\n* Oil\n* More oil\n* Simmer for 3-4 mins\n\nBowl:\n* Salt\n* Honey"))
    #expect(reopened.position(way: "a", in: edited, asOf: start)?.step == 4)
    #expect(reopened.position(way: "a", in: CookPlan(RecipeNote.parse("* bread")), asOf: start) == nil, "Its line has gone")

    #expect(CookProgress(defaults: defaults, asOf: start.addingTimeInterval(25 * 3_600)).places.isEmpty, "By the next evening it starts again")
    reopened.clear(way: "a")
    #expect(reopened.position(way: "a", in: plan, asOf: start) == nil)
    #expect(defaults.data(forKey: CookProgress.defaultsKey) == nil)
}

// MARK: - Timers

@Test func aRangeRingsTwice() {
    let timer = timer()
    #expect(timer.rings == [180, 240])
    #expect(timer.nextRing(asOf: start)?.at == 180)
    #expect(timer.remaining(asOf: start.addingTimeInterval(100)) == 80)
    #expect(timer.remaining(asOf: start.addingTimeInterval(100.4)) == 80, "Rounded up, or it would say 0:00 a second early")
    #expect(timer.nextRing(asOf: start.addingTimeInterval(180))?.index == 1)
    #expect(timer.remaining(asOf: start.addingTimeInterval(200)) == 40)
    #expect(timer.progress(asOf: start.addingTimeInterval(120)) == 0.5)
    #expect(!timer.isFinished(asOf: start.addingTimeInterval(239)))
    #expect(timer.isFinished(asOf: start.addingTimeInterval(240)))
    #expect(timer.remaining(asOf: start.addingTimeInterval(9_000)) == 0)
    #expect(timer.ringDates(after: start.addingTimeInterval(200)).map(\.index) == [1])
    #expect(timerOf(720).rings == [720])
}

private func timerOf(_ seconds: Int) -> CookTimer { timer(RecipeTime(minSeconds: seconds, maxSeconds: seconds)) }

@Test func aPauseMovesTheRingsByAsLongAsItLasted() {
    var timer = timer()
    timer.pause(asOf: start.addingTimeInterval(60))
    #expect(timer.isPaused)
    #expect(timer.ringDates(after: start).isEmpty, "Nothing to schedule while it's paused")
    #expect(timer.remaining(asOf: start.addingTimeInterval(5_000)) == 120)
    timer.resume(asOf: start.addingTimeInterval(600))
    #expect(timer.remaining(asOf: start.addingTimeInterval(600)) == 120)
    #expect(timer.ringDates(after: start.addingTimeInterval(600)).first?.date == start.addingTimeInterval(720))
    timer.resume(asOf: start.addingTimeInterval(700))
    #expect(timer.remaining(asOf: start.addingTimeInterval(600)) == 120, "Resuming twice moves it once")

    var done = timerOf(10)
    done.pause(asOf: start.addingTimeInterval(11))
    #expect(!done.isPaused, "One that has rung can't be paused")
}

@MainActor
@Test func timersOutliveTheApp() throws {
    let defaults = freshDefaults()
    var changes = 0
    let timers = CookTimers(defaults: defaults, asOf: start) { changes += 1 }
    let time = RecipeTime(minSeconds: 180, maxSeconds: 240)
    func begin(_ line: Int, at date: Date) -> CookTimer {
        timers.start(
            recipeURI: "r", recipeName: "Toast", place: CookTimerPlace(way: "w", line: line, mark: 0).string,
            lineText: "line \(line)", label: "3-4 mins", time: time, asOf: date
        )
    }
    let first = begin(1, at: start)
    let second = begin(2, at: start.addingTimeInterval(30))
    #expect(timers.timers.count == 2, "Several can run")
    #expect(begin(1, at: start.addingTimeInterval(60)) == first, "A second tap shows it, and doesn't start it over")
    #expect(changes == 2)
    #expect(timers.nextRing(after: start) == start.addingTimeInterval(180))

    let reopened = CookTimers(defaults: defaults, asOf: start.addingTimeInterval(100))
    #expect(reopened.timers == [first, second])
    #expect(reopened.timer(at: first.place, lineText: "line 1") == first)
    #expect(reopened.timer(at: first.place, lineText: "something else now") == nil, "The note was edited")

    reopened.pause(first.id, asOf: start.addingTimeInterval(100))
    #expect(reopened.timers[0].isPaused)
    reopened.stop(second.id)
    #expect(CookTimers(defaults: defaults, asOf: start.addingTimeInterval(100)).timers.map(\.id) == [first.id])

    // Rung half an hour ago and nobody looked: not worth showing any more. A
    // paused one waits as long as it's left.
    #expect(CookTimers(defaults: defaults, asOf: start.addingTimeInterval(90_000)).timers.count == 1)
    reopened.resume(first.id, asOf: start.addingTimeInterval(100))
    #expect(CookTimers(defaults: defaults, asOf: start.addingTimeInterval(90_000)).timers.isEmpty)
}

@MainActor
@Test func finishingADishKeepsWhatIsStillGoing() {
    let timers = CookTimers(defaults: freshDefaults(), asOf: start)
    for (recipe, line, seconds) in [("r", 1, 60), ("r", 2, 7_200), ("other", 3, 60)] {
        timers.start(
            recipeURI: recipe, recipeName: "", place: CookTimerPlace(way: recipe, line: line, mark: 0).string,
            lineText: "\(line)", label: "", time: RecipeTime(minSeconds: seconds, maxSeconds: seconds), asOf: start
        )
    }
    timers.clearFinished(forRecipe: "r", asOf: start.addingTimeInterval(120))
    #expect(timers.timers.map(\.lineText) == ["2", "3"], "The dough in the fridge, and another dish's")
    timers.prune(keeping: { $0 == "other" }, asOf: start.addingTimeInterval(120))
    #expect(timers.timers.map(\.lineText) == ["3"])
}

@Test func aTimersPlaceSurvivesBeingWrittenDown() {
    let place = CookTimerPlace(way: "x-coredata://ABC/SharedRecipeWay/p1", line: 12, mark: 1)
    #expect(CookTimerPlace(place.string) == place)
    #expect(CookTimerPlace("nonsense") == nil)
    #expect(CookTimerPlace("w#x#1") == nil)
}

// MARK: - What the clock says

@Test func theClockSaysWhatItIsCountingTo() {
    let running = timer()
    let early = CookTimerFace(running, asOf: start.addingTimeInterval(106))
    #expect(early.state == .running)
    #expect(early.clock == "1:14")
    #expect(early.caption == "until 3 mins")
    #expect(early.tick == 0.75)
    #expect(early.tickLabel == "3")
    #expect(early.longest == "4 mins")
    #expect(early.spoken == "1 minute 14 seconds until 3 minutes")

    let between = CookTimerFace(running, asOf: start.addingTimeInterval(200))
    #expect(between.clock == "0:40")
    #expect(between.caption == "3 mins up, until 4 mins")

    let over = CookTimerFace(running, asOf: start.addingTimeInterval(400))
    #expect(over.state == .finished)
    #expect(over.clock == "0:00")
    #expect(over.caption == "4 mins are up")
    #expect(over.progress == 1)

    var paused = running
    paused.pause(asOf: start.addingTimeInterval(60))
    #expect(CookTimerFace(paused, asOf: start.addingTimeInterval(900)).caption == "paused")
    #expect(CookTimerFace(paused, asOf: start.addingTimeInterval(900)).clock == "2:00")

    let waiting = CookTimerFace(waiting: RecipeTime(minSeconds: 5_400, maxSeconds: 5_400))
    #expect(waiting.state == .waiting)
    #expect(waiting.clock == "1:30:00")
    #expect(waiting.tick == nil)
    #expect(CookTimerFace(timerOf(60), asOf: start.addingTimeInterval(61)).caption == "1 min is up")
}

@Test(arguments: [
    (74, "1:14", "1 min 14 secs"), (0, "0:00", "0 secs"), (3_600, "1:00:00", "1 hour"), (5_430, "1:30:30", "1 hour 30 mins 30 secs"), (-4, "0:00", "0 secs"),
])
func secondsReadAsTimes(seconds: Int, face: String, words: String) {
    #expect(CookClock.face(seconds) == face)
    #expect(CookClock.short(max(seconds, 0)) == words)
}

// MARK: - Which notifications wait

@Test func everyRingIsANotificationAndAPausedTimerHasNone() {
    var paused = timer(line: 9)
    paused.pause(asOf: start)
    let running = timer()
    let plan = RecipeAlertPlanner.plan(timers: [running, paused], reminders: [], asOf: start, calendar: calendar)
    #expect(plan.map(\.identifier) == ["recipes.timer.\(running.id.uuidString).0", "recipes.timer.\(running.id.uuidString).1"])
    #expect(plan.map(\.title) == ["3 minutes are up", "4 minutes are up"])
    #expect(plan.map(\.moment) == [.at(start.addingTimeInterval(180)), .at(start.addingTimeInterval(240))])
    #expect(plan.allSatisfy { $0.ringsOnScreen && $0.body == "Simmer for 3-4 mins" && $0.subtitle == "Toast" })
    #expect(plan.allSatisfy { $0.destination == .cooking("r", place: running.place) }, "The timer that rang, not a guess among them")
    #expect(RecipeAlertPlanner.plan(timers: [running], reminders: [], asOf: start.addingTimeInterval(200), calendar: calendar).count == 1)
    #expect(RecipeAlertPlanner.plan(timers: [timerOf(3_600)], reminders: [], asOf: start, calendar: calendar).first?.title == "1 hour is up")
}

/// iOS keeps 64 pending for the whole app and drops the furthest without a
/// word, so eight is all Recipes may ever have waiting.
@Test func neverMoreThanEightAreWaiting() {
    let timers = (0..<9).map { timer(line: $0, at: start.addingTimeInterval(Double($0))) }
    #expect(RecipeAlertPlanner.plan(timers: timers, reminders: [], asOf: start, calendar: calendar).count == 8)

    let now = date(12, 13, 9)
    let reminders = (0..<6).map { index in
        NightBeforeReminder(recipeURI: "r\(index)", recipeName: "Dish \(index)", cookingOn: date(12, 15 + index, 12), words: "soak", calendar: calendar)
    }
    let late = (0..<9).map { timer(line: $0, at: now.addingTimeInterval(Double($0))) }
    let plan = RecipeAlertPlanner.plan(timers: late, reminders: reminders, asOf: now, calendar: calendar)
    #expect(plan.count == RecipeAlertPlanner.maximumPending)
    #expect(plan.filter { !$0.ringsOnScreen }.map(\.destination) == ["r0", "r1", "r2", "r3"].map { .recipe($0) }, "The soonest evenings")
    #expect(plan.filter(\.ringsOnScreen).count == 4, "The soonest rings")
    #expect(Set(plan.map(\.identifier)).count == 8)
}

/// A third ranged timer, with four reminders set, was silent at both its rings:
/// nothing scheduled them once the first two had gone, and the app took it that
/// the system would.
@MainActor
@Test func aRingThatDidntFitIsStillHeard() {
    let now = date(12, 13, 9)
    let reminders = (0..<4).map { index in
        NightBeforeReminder(recipeURI: "r\(index)", recipeName: "Dish \(index)", cookingOn: date(12, 15 + index, 12), words: "soak", calendar: calendar)
    }
    let timers = [(180, 240), (360, 420), (600, 720)].enumerated().map { index, time in
        timer(RecipeTime(minSeconds: time.0, maxSeconds: time.1), line: index, at: now)
    }
    func rings(asOf moment: Date) -> Set<Date> {
        Set(RecipeAlertPlanner.plan(timers: timers, reminders: reminders, asOf: moment, calendar: calendar).compactMap {
            if case .at(let date) = $0.moment { date } else { nil }
        })
    }
    let last = now.addingTimeInterval(720)
    #expect(rings(asOf: now).count == 4)
    #expect(!RecipeAlerts.isScheduled(last, among: rings(asOf: now)), "The app makes the noise")
    #expect(RecipeAlerts.isScheduled(last, among: rings(asOf: now.addingTimeInterval(361))), "Two have gone, so the plan has room")
    #expect(RecipeAlerts.isScheduled(last, among: nil), "Not planned yet since the app opened: the system still has the last plan")
}

@Test func onlyOurOwnNotificationsAreOursToTakeAway() {
    #expect(RecipeAlertPlanner.isOurs("recipes.timer.x.0"))
    #expect(RecipeAlertPlanner.isOurs("recipes.nightBefore.x"))
    for other in ["tv.newEpisode.1", "finance.monthStart.1", "recipes", "multitrack.alert.recipes.timer."] {
        #expect(!RecipeAlertPlanner.isOurs(other))
    }
}

@Test func aTappedNotificationSaysWhichDish() {
    let place = CookTimerPlace(way: "x-coredata://A/SharedRecipeWay/p3", line: 12, mark: 1).string
    for destination in [
        RecipeDestination.recipe("x-coredata://A/SharedRecipe/p1"),
        .cooking("x-coredata://A/SharedRecipe/p2", place: nil), .cooking("x-coredata://A/SharedRecipe/p2", place: place),
    ] {
        #expect(RecipeDestination(destination.string) == destination)
    }
    #expect(RecipeDestination("recipes.cook:") == nil)
    #expect(RecipeDestination("tv.upnext") == nil)
    #expect(RecipeDestination("finance.report:2026-09") == nil)
}

/// The app makes its own noise only when the system's notification won't.
@MainActor
@Test func theAppRingsWhenTheSystemCannot() {
    #expect(RecipeAlerts.hears(status: .authorized, sound: .enabled))
    #expect(!RecipeAlerts.hears(status: .authorized, sound: .disabled))
    #expect(!RecipeAlerts.hears(status: .denied, sound: .enabled))
    #expect(!RecipeAlerts.hears(status: .notDetermined, sound: .notSupported))
    #expect(!RecipeAlerts.hears(status: .provisional, sound: .enabled), "Delivered without a sound")
    #expect(TimerBell.isOnTime(start, asOf: start.addingTimeInterval(0.2)))
    #expect(!TimerBell.isOnTime(start, asOf: start.addingTimeInterval(600)), "The app was asleep, and it rang ten minutes ago")
}

// MARK: - The night before

@Test func theReminderIsAtEightTheEveningBefore() throws {
    let now = date(12, 13, 9)
    #expect(NightBefore.defaultDay(asOf: now, calendar: calendar) == date(12, 14, 0))
    let fires = try #require(NightBefore.fireDate(cookingOn: date(12, 14, 12), calendar: calendar))
    #expect(fires == date(12, 13, 20))
    #expect(NightBefore.canRemind(cookingOn: date(12, 14, 12), asOf: now, calendar: calendar))
    #expect(!NightBefore.canRemind(cookingOn: date(12, 14, 12), asOf: date(12, 13, 21), calendar: calendar), "Nine at night is too late for tomorrow")
    #expect(!NightBefore.canRemind(cookingOn: now, asOf: now, calendar: calendar), "And today's evening before was yesterday")

    #expect(NightBefore.explanation(cookingOn: date(12, 14, 12), asOf: now, calendar: calendar) == "Reminds you today at 8 pm, on this device.")
    #expect(NightBefore.explanation(cookingOn: date(12, 17, 12), asOf: now, calendar: calendar) == "Reminds you on Wednesday at 8 pm, on this device.")
    #expect(NightBefore.explanation(cookingOn: date(12, 14, 12), asOf: date(12, 13, 21), calendar: calendar).hasPrefix("It’s past 8 pm"))
    #expect(NightBefore.explanation(cookingOn: now, asOf: now, calendar: calendar).hasPrefix("The evening before has gone"))

    let reminder = NightBeforeReminder(recipeURI: "r", recipeName: "Tacos", cookingOn: date(12, 14, 12), words: "soak beans", calendar: calendar)
    let plan = RecipeAlertPlanner.plan(timers: [], reminders: [reminder], asOf: now, calendar: calendar)
    #expect(plan.first?.title == "Start tonight for Tacos")
    #expect(plan.first?.body == "soak beans", "In the note's own words")
    #expect(plan.first?.ringsOnScreen == false)
    #expect(plan.first?.moment == .on(DateComponents(year: 2026, month: 12, day: 13, hour: 20, minute: 0)))
    #expect(RecipeAlertPlanner.plan(timers: [], reminders: [reminder], asOf: date(12, 13, 21), calendar: calendar).isEmpty, "Never in the past")
}

@MainActor
@Test func oneReminderPerRecipeAndFourInAll() {
    let defaults = freshDefaults()
    let now = Date.now
    let store = NightBeforeStore(defaults: defaults, asOf: now)
    func reminder(_ recipe: String, in days: Int) -> NightBeforeReminder {
        NightBeforeReminder(recipeURI: recipe, recipeName: recipe, cookingOn: now.addingTimeInterval(Double(days) * 86_400), words: "soak")
    }
    #expect(store.set(reminder("a", in: 3), asOf: now))
    #expect(store.set(reminder("a", in: 5), asOf: now), "In place of the one it had")
    #expect(store.reminders.count == 1)
    #expect(!store.set(reminder("b", in: 0), asOf: now), "That evening has gone")
    for recipe in ["b", "c", "d"] { #expect(store.set(reminder(recipe, in: 4), asOf: now)) }
    #expect(!store.set(reminder("e", in: 4), asOf: now), "Refused, not dropped")
    #expect(store.hasRoom(forRecipe: "a", asOf: now), "Its own can always be changed")

    #expect(NightBeforeStore(defaults: defaults, asOf: now).reminders.count == 4)
    store.update(recipe: "a", name: "Tacos", words: "soak the beans")
    #expect(store.reminder(forRecipe: "a", asOf: now)?.words == "soak the beans")
    store.update(recipe: "a", name: "Tacos", words: "")
    #expect(store.reminder(forRecipe: "a", asOf: now) == nil, "Nothing in it starts the night before any more")
    store.cancel(recipe: "b")
    store.prune(keeping: { $0 == "c" }, asOf: now)
    #expect(store.reminders.map(\.recipeURI) == ["c"])
}

@MainActor
@Test func theReminderSpeaksForTheWayOnScreen() {
    let recipe = SharedRecipe(name: "Tacos", cookbook: makeCookbook())
    let first = recipe.addWay(note: "* soak beans overnight")
    let second = recipe.addWay(note: "* open a can")
    #expect(recipe.nightBeforeWords(preferring: first) == ["soak beans overnight"])
    #expect(recipe.nightBeforeWords(preferring: second) == ["soak beans overnight"], "The other way's, when this one has none")
    first.note = "* open a can"
    #expect(recipe.nightBeforeWords().isEmpty)

    // Set from the first way, with the second saying something else.
    first.note = "* soak beans overnight"
    second.note = "* soak peas overnight"
    #expect(recipe.currentWords(for: "soak beans overnight") == "soak beans overnight")
    first.note = "* soak chickpeas overnight"
    #expect(recipe.currentWords(for: "soak beans overnight") == "soak peas overnight", "Edited away, so what it says now")
    second.note = ""
    first.note = ""
    #expect(recipe.currentWords(for: "soak beans overnight").isEmpty)
}
