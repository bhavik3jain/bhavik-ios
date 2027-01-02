import Core
import CoreData
import Foundation
import Testing
import UserNotifications
@testable import MealTracker

private func at(_ key: String, _ minute: Int, _ calendar: Calendar = calendar()) -> Date {
    ClockTime.date(minute, on: day(key).date(in: calendar), calendar: calendar)!
}

private func chilli(_ steps: [PrepStep], on key: String = "2026-12-22", for eaters: [MealEater] = []) -> PlannedMeal {
    var chilli = meal("Chilli + Rice", key, for: eaters)
    chilli.prep = steps
    return chilli
}

private let soak = PrepStep(.soak, "the beans", PrepStep.nightBefore, id: "soak")
private let chop = PrepStep(.chop, "", .before(minutes: 60), id: "chop")

private func tasks(_ meals: [PlannedMeal], ideas: [MealIdea] = [], times: MealTimes = MealTimes(), covers: [PrepCover] = [], asOf now: Date = noon("2026-12-21"), _ calendar: Calendar = calendar()) -> [MealPrepTask] {
    MealPrepPlanner.tasks(meals: meals, ideas: ideas, roster: household, times: times, covers: covers, asOf: now, calendar: calendar)
}

private func alerts(_ tasks: [MealPrepTask], ticked: Set<String> = [], asOf now: Date = noon("2026-12-21"), limit: Int = MealPrepPlanner.maximumPending) -> [MealPrepPlanner.Alert] {
    MealPrepPlanner.alerts(tasks, ticked: ticked, asOf: now, limit: limit, calendar: calendar(), locale: us)
}

// MARK: - What's ahead

@Test func aReminderSaysWhatForWhichMealAndWhen() throws {
    let alerts = alerts(tasks([chilli([soak, chop])]))
    #expect(alerts.map(\.title) == ["Soak the beans for Tuesday’s dinner", "Prep for Tuesday’s dinner"])
    #expect(alerts.map(\.body) == Array(repeating: "Chilli + Rice · Tue, Dec 22 at 6:30 PM", count: 2))
    #expect(alerts.map(\.date) == [at("2026-12-21", 1200), at("2026-12-22", 1050)])
    #expect(alerts.allSatisfy { $0.identifier.hasPrefix("meals.prep.") })
    var snack = PlannedMeal(id: "s", day: day("2026-12-22"), slot: .extra, title: "Hummus", slotKey: "k", slotName: "Snack")
    snack.prep = [soak, chop]
    let extra = MealPrepPlanner.alerts(tasks([snack]), ticked: [], asOf: noon("2026-12-21"), calendar: calendar(), locale: us)
    #expect(extra.map(\.title) == ["Soak the beans for Tuesday’s Snack"], "No time, so nothing counts back from it")
    #expect(extra.first?.body == "Hummus · Tue, Dec 22")
}

@Test func timesGoneByAreNotReminded() {
    let meals = [chilli([soak, chop])]
    #expect(alerts(tasks(meals, asOf: at("2026-12-22", 600)), asOf: at("2026-12-22", 600)).map(\.title) == ["Prep for Tuesday’s dinner"])
    #expect(tasks(meals, asOf: at("2026-12-22", 1111)).isEmpty, "Dinner's over")
    #expect(tasks([chilli([chop], on: "2026-12-20")]).isEmpty)
    #expect(tasks([chilli([PrepStep(.thaw, "", .clock(daysBefore: 0, minute: 1200))])]).isEmpty, "After the meal")
}

@Test func aMovedOrRemovedMealMovesOrTakesItsReminders() {
    let meal = chilli([soak])
    var moved = meal
    moved.time = 1200
    moved = PlannedMeal(id: meal.id, day: day("2026-12-24"), slot: .lunch, title: meal.title, prep: meal.prep)
    let (before, after) = (alerts(tasks([meal])), alerts(tasks([moved])))
    #expect(before.map(\.identifier) == after.map(\.identifier), "In place of the old one")
    #expect(after.first?.date == at("2026-12-23", 1200) && after.first?.title == "Soak the beans for Thursday’s lunch")
    #expect(tasks([]).isEmpty)
    #expect(alerts(tasks([chilli([chop])], times: MealTimes(dinner: 1200))).first?.date == at("2026-12-22", 1140), "The household eats later now")
}

@Test func nobodyIsRemindedOfAMealNobodyHas() {
    let day = "2026-12-22"
    func count(_ meals: [PlannedMeal]) -> Int { tasks(meals).count }
    var away = chilli([soak])
    away.state = .notNeeded
    #expect(count([away]) == 0)
    #expect(count([chilli([soak], for: [mia])]) == 1)
    #expect(count([chilli([soak], for: [mia]), meal("", day, for: [mia], state: .notNeeded)]) == 0)
    #expect(count([chilli([soak], for: [mia, leo]), meal("", day, for: [mia], state: .notNeeded)]) == 1)
    #expect(count([chilli([soak]), meal("Toast", day, for: [mia, leo, nora])]) == 0, "Everyone has something else")
    #expect(tasks([chilli([soak], for: [mia]), meal("Pasta", day)]).map(\.eaters) == ["Mia"])
}

@Test func twoCopiesOfAMealRemindOnce() {
    let one = chilli([soak])
    let two = chilli([soak.copied()])
    let both = tasks([one, two])
    #expect(both.count == 1 && both.first?.keys.count == 2)
    #expect(alerts(both, ticked: [both[0].keys[1]]).isEmpty, "Ticked as either")
    var pasta = chilli([soak])
    pasta = PlannedMeal(id: pasta.id, day: pasta.day, slot: .dinner, title: "Dal", eaters: [mia], prep: pasta.prep)
    #expect(tasks([one, pasta]).count == 2, "Another dish's beans")
}

@Test func onlyTheSixteenSoonestWait() {
    #expect(MealPrepPlanner.maximumPending == 16)
    let meals = (0..<20).map { chilli([soak, chop], on: day("2027-01-10").adding(days: -$0).key) }
    let alerts = alerts(tasks(meals))
    #expect(alerts.count == 16 && alerts.map(\.date) == alerts.map(\.date).sorted())
    #expect(alerts.first?.date == at("2026-12-21", 1200) && alerts.last?.date == at("2026-12-29", 1050))
}

/// 8 March 2026, and 1 November: an hour that isn't there, and one twice.
@Test func theClocksChanging() {
    let breakfast = { (key: String) in
        PlannedMeal(id: key, day: day(key), slot: .breakfast, title: "Oats", prep: [PrepStep(.soak, "", .before(minutes: 600)), PrepStep(.thaw, "", PrepStep.nightBefore)])
    }
    let spring = tasks([breakfast("2026-03-08")], asOf: noon("2026-03-07"))
    #expect(spring.map(\.due) == [at("2026-03-07", 1200), at("2026-03-07", 1260)], "Ten hours before eight is nine the night before")
    #expect(tasks([breakfast("2026-11-01")], asOf: noon("2026-10-31")).map(\.due) == [at("2026-10-31", 1200), at("2026-10-31", 1380)])
    #expect(spring.map(\.mealAt) == [at("2026-03-08", 480), at("2026-03-08", 480)])
}

@Test func theMealIsOnItsDayWhereverYouAre() {
    for zone in ["Pacific/Kiritimati", "Asia/Kolkata", "Pacific/Pago_Pago"] {
        let there = calendar(zone)
        let task = tasks([chilli([soak])], asOf: at("2026-12-21", 600, there), there).first
        #expect(task?.due == at("2026-12-21", 1200, there), "\(zone)")
    }
    // The reader's own calendar isn't the plan's.
    let buddhist = calendar("America/New_York", firstWeekday: 1, .buddhist)
    #expect(tasks([chilli([soak])], buddhist).map(\.due) == [at("2026-12-21", 1200)])
}

@Test func whatRecipesRemindsOfIsntSaidTwice() {
    var idea = MealIdea(id: "i", title: "Chilli + Rice")
    (idea.recipeKey, idea.recipeName) = ("k", "Bean Chilli")
    func cover(_ name: String = "Bean Chilli", key: String = "", day: Int = 22) -> PrepCover {
        PrepCover(recipeKey: key, recipeName: name, year: 2026, month: 12, day: day, words: "Soak beans overnight")
    }
    let meals = [chilli([soak, PrepStep(.thaw, "the stock", PrepStep.nightBefore)])]
    func left(_ cover: PrepCover, _ ideas: [MealIdea]) -> [String] { tasks(meals, ideas: ideas, covers: [cover]).map(\.step.title) }
    #expect(left(cover(), [idea]) == ["Thaw the stock"])
    #expect(left(cover("Renamed", key: "k"), [idea]) == ["Thaw the stock"])
    #expect(left(cover(), []).count == 2, "Another dish, as far as anyone can tell")
    #expect(left(cover("Chilli + Rice"), []) == ["Thaw the stock"])
    #expect(left(cover(day: 23), [idea]).count == 2)
}

// MARK: - On the Week screen

@Test func theListIsWhatsDueWithinADayOrLate() {
    let now = at("2026-12-22", 600)
    let all = tasks([chilli([soak, chop]), chilli([soak], on: "2026-12-23"), chilli([soak], on: "2026-12-24")], asOf: now)
    let soon = MealPrepPlanner.soon(all, asOf: now)
    #expect(soon.map(\.due) == [at("2026-12-21", 1200), at("2026-12-22", 1050), at("2026-12-22", 1200)])
    func due(_ index: Int) -> String { MealDayText.due(soon[index].due, asOf: now, calendar: calendar(), locale: us) }
    #expect(due(0) == "Was due yesterday at 8:00 PM" && due(1) == "Today at 5:30 PM")
}

@MainActor
@Test func aTickStaysOnThisDeviceAndStopsTheReminder() throws {
    let name = "MealPrepTicks-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    var changes = 0
    let ticks = MealPrepTicks(defaults: defaults, asOf: noon("2026-12-21")) { changes += 1 }
    let task = try #require(tasks([chilli([soak])]).first)
    ticks.toggle(task, asOf: noon("2026-12-21"))
    #expect(alerts([task], ticked: ticks.ticked).isEmpty && changes == 1)
    #expect(MealPrepTicks(defaults: defaults, asOf: noon("2026-12-22")).ticked == ticks.ticked)
    #expect(MealPrepTicks(defaults: defaults, asOf: noon("2027-02-22")).ticked.isEmpty, "Long over")
    ticks.toggle(task)
    #expect(alerts([task], ticked: ticks.ticked).count == 1)
}

@Test func aStepThatWontBeHeardSaysWhy() {
    #expect(chop.problem(mealMinute: nil) != nil && chop.problem(mealMinute: 1110) == nil)
    #expect(soak.problem(mealMinute: nil) == nil)
    #expect(PrepStep(.thaw, "", .clock(daysBefore: 0, minute: 1200)).problem(mealMinute: 1110) != nil)
}

// MARK: - Notifications

@Test func onlyWhatChangedIsScheduledAgain() throws {
    let wanted = alerts(tasks([chilli([soak, chop])])).map { MealPrepReminders.request(for: $0, calendar: calendar()) }
    let content = UNMutableNotificationContent()
    let gone = UNNotificationRequest(identifier: "meals.prep.gone", content: content, trigger: nil)
    #expect(MealPrepReminders.plan(pending: [], wanted: wanted).adding == wanted)
    #expect(MealPrepReminders.plan(pending: wanted, wanted: wanted) == .init())
    #expect(MealPrepReminders.plan(pending: wanted + [gone], wanted: [wanted[1]]).removing == [wanted[0].identifier, "meals.prep.gone"])
    let later = alerts(tasks([chilli([soak, chop])], times: MealTimes(dinner: 1170))).map { MealPrepReminders.request(for: $0, calendar: calendar()) }
    #expect(MealPrepReminders.plan(pending: wanted, wanted: later).adding.count == 2)

    let request = try #require(wanted.first)
    let trigger = try #require(request.trigger as? UNCalendarNotificationTrigger)
    #expect(trigger.dateComponents.hour == 20 && trigger.dateComponents.day == 21 && !trigger.repeats)
    #expect(request.content.userInfo[SharedChangeNotifications.reminderUserInfoKey] as? Bool == true)
    #expect(request.content.userInfo[SharedChangeNotifications.moduleUserInfoKey] as? String == "meals")
}

@Test func aTapFindsTheMealWhereItIsNow() throws {
    let meal = chilli([soak])
    let string = try #require(alerts(tasks([meal])).first?.destination)
    let destination = try #require(MealDestination(string))
    #expect(destination == MealDestination(mealID: meal.id, ref: meal.ref))
    let moved = PlannedMeal(id: meal.id, day: day("2026-12-25"), slot: .lunch, title: meal.title)
    #expect(destination.ref(among: [moved]) == moved.ref && destination.ref(among: []) == meal.ref)
    let snack = MealDestination(mealID: "x-coredata://a|b/p1", ref: .extra(on: day("2026-12-25")))
    #expect(MealDestination(snack.string) == snack)
    for other in ["recipes.recipe:x", "meals.meal:", "meals.meal:2026-12-25|supper||x", "tv.upnext"] { #expect(MealDestination(other) == nil, "\(other)") }
}

@Test func prepRemindersAreOnUntilTurnedOffHere() throws {
    let name = "MealPrepReminders-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    #expect(MealPrepReminders.isEnabled(defaults: defaults))
    defaults.set(false, forKey: MealPrepReminders.enabledKey)
    #expect(!MealPrepReminders.isEnabled(defaults: defaults))
    #expect(MealPrepReminders.Hearing.denied.notice != nil && MealPrepReminders.Hearing.on.notice == nil)
}

@MainActor
@Test func theStoresMealsAreWhatIsPlannedFrom() throws {
    let desk = makeDesk()
    try edit(desk) { $0.lines[0].type("Chilli"); $0.lines[0].prep = [chop] }
    func titles() -> [String] {
        alerts(MealPrepReminders.tasks(in: desk.context, container: desk.container, covers: [], asOf: noon("2026-12-20"), calendar: calendar()), asOf: noon("2026-12-20")).map(\.title)
    }
    #expect(titles() == ["Prep for Monday’s dinner"])
    desk.move(MealMove(dinner, to: MealSlotRef(day: day("2026-12-22"), slot: .lunch)))
    #expect(titles() == ["Prep for Tuesday’s lunch"])
    desk.clear(MealSlotRef(day: day("2026-12-22"), slot: .lunch))
    #expect(titles().isEmpty)
}
