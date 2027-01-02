#if DEBUG
import Core
import CoreData
import Foundation

/// Adds a trip under way, two coming up and one finished, so the module has
/// something in it on a fresh simulator. Debug builds only, only when launched
/// with `-TripSeed YES`, and never once any trip exists — the dates are built
/// around today, so seeding twice would stack a second copy of every trip.
public enum TripDebugSeed {
    public static var isRequested: Bool {
        // Never against a store `TripLegacyMigration` has already run against —
        // that device may be holding real, possibly-shared trips (or simply
        // have already decided there was nothing to migrate), and stacking
        // fake ones on top of either is never what `-TripSeed` is asking for.
        UserDefaults.standard.bool(forKey: "TripSeed") && !TripLegacyMigration.hasRun
    }

    @MainActor
    public static func run(context: NSManagedObjectContext, asOf now: Date = .now) {
        let existing = (try? context.count(for: SharedTrip.fetchRequest())) ?? 0
        guard existing == 0 else { return }

        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        // `-TripSeedShift 10` starts them all that much later, so the trip under
        // way is one coming up instead.
        let shift = UserDefaults.standard.integer(forKey: "TripSeedShift")
        func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset + shift, to: today) ?? today }
        func at(_ offset: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day(offset)) ?? day(offset)
        }

        // In progress: today is day 3 of 9.
        let rome = SharedTrip(context: context, title: "Rome & Amalfi", destination: "Rome, Italy", startDate: day(-2), endDate: day(6))
        rome.latitude = 41.9028
        rome.longitude = 12.4964

        let places: [(String, ItemKind, Int, Date?, Int, String, Double, Double, Bool)] = [
            ("Hotel de Russie", .lodging, 0, at(-2, 15), 0, "Via del Babuino 9", 41.9105, 12.4768, true),
            ("Colosseum", .sight, 0, at(-2, 17), 90, "Piazza del Colosseo", 41.8902, 12.4922, true),
            ("Vatican Museums", .sight, 1, at(-1, 9), 180, "Viale Vaticano", 41.9065, 12.4536, true),
            ("Galleria Borghese", .sight, 2, at(0, 9, 30), 90, "Piazzale Scipione Borghese 5", 41.9142, 12.4921, true),
            ("Lunch at Armando al Pantheon", .food, 2, at(0, 13), 0, "Salita dei Crescenzi 31", 41.8989, 12.4768, true),
            ("Da Enzo al 29", .food, 2, at(0, 20), 0, "Via dei Vascellari 29", 41.8886, 12.4775, false),
            ("Wander Trastevere", .activity, 2, nil, 0, "Trastevere", 41.8894, 12.4700, false),
            ("Pantheon", .sight, 3, at(1, 10), 60, "Piazza della Rotonda", 41.8986, 12.4769, false),
            ("Train to Salerno", .transit, 4, at(2, 8, 45), 90, "Roma Termini", 41.9010, 12.5018, false),
            ("Amalfi apartment", .lodging, 4, at(2, 14), 0, "Via Lorenzo d'Amalfi", 40.6340, 14.6027, false),
            ("Path of the Gods", .activity, 5, at(3, 8), 240, "Bomerano", 40.6260, 14.5320, false),
        ]
        for (order, place) in places.enumerated() {
            let item = SharedItineraryItem(context: context, title: place.0, kind: place.1, dayIndex: place.2, startTime: place.3, sortOrder: order)
            item.durationMinutes = place.4
            item.address = place.5
            item.latitude = place.6
            item.longitude = place.7
            if place.8 { item.toggleDone(asOf: now) }
            if place.0 == "Da Enzo al 29" { item.detail = "Dinner" }
            item.trip = rome
        }

        // Ideas: not on any day yet, spread out from the centre so Nearby has
        // something in every bucket from the Pantheon, plus one with no place
        // for its "add an address" footer.
        let ideas: [(String, ItemKind, String, Double?, Double?, String)] = [
            ("Gelato at Giolitti", .food, "Via degli Uffici del Vicario 40", 41.9010, 12.4776, "Near the Pantheon"),
            ("Sant'Ignazio ceiling", .sight, "Piazza di Sant'Ignazio", 41.8990, 12.4797, "Stand on the marble disc"),
            ("Aventine keyhole", .sight, "Piazza dei Cavalieri di Malta", 41.8833, 12.4787, ""),
            ("Appian Way by bike", .activity, "Via Appia Antica 58", 41.8580, 12.5160, "Rent at the visitor centre"),
            ("Ostia Antica", .sight, "Viale dei Romagnoli 717", 41.7556, 12.2918, "Half a day by train"),
            ("Pasta-making class", .activity, "", nil, nil, "Maria's recommendation"),
        ]
        for (order, idea) in ideas.enumerated() {
            let item = SharedItineraryItem(context: context, title: idea.0, kind: idea.1, dayIndex: SharedItineraryItem.unassignedDayIndex, sortOrder: order)
            item.address = idea.2
            item.latitude = idea.3
            item.longitude = idea.4
            item.detail = idea.5
            item.trip = rome
        }

        let outbound = SharedFlight(context: context, airlineCode: "BA", number: "285", originCode: "LHR", destinationCode: "FCO", dayIndex: 0)
        outbound.departsAt = at(-2, 8, 5)
        outbound.arrivesAt = at(-2, 11, 45)
        outbound.seat = "14A"
        outbound.confirmationCode = "ABC123"
        outbound.trip = rome
        let home = SharedFlight(context: context, airlineCode: "BA", number: "286", originCode: "FCO", destinationCode: "LHR", dayIndex: 8)
        home.departsAt = at(6, 18, 40)
        home.arrivesAt = at(6, 20, 25)
        home.seat = "32K"
        home.terminal = "3"
        home.confirmationCode = "ABC123"
        home.trip = rome

        let hotel = SharedBooking(context: context, title: "Hotel de Russie", kind: .lodging, code: "RM-88412", provider: "Rome")
        hotel.startsAt = day(-2)
        hotel.endsAt = day(2)
        hotel.trip = rome
        let flat = SharedBooking(context: context, title: "Amalfi apartment", kind: .lodging, code: "HMX4920", provider: "Amalfi")
        flat.startsAt = day(2)
        flat.endsAt = day(6)
        flat.secureNote = "4471#"
        flat.trip = rome
        let car = SharedBooking(context: context, title: "Avis · Salerno station", kind: .car, code: "IT-77301", provider: "Avis")
        car.startsAt = at(2, 11)
        car.trip = rome

        seedSplit(on: rome, context: context, at: at, asOf: now)

        // Upcoming: one inside the forecast window, one well beyond it.
        let lisbon = SharedTrip(context: context, title: "Lisbon long weekend", destination: "Lisbon, Portugal", startDate: day(5 + 9), endDate: day(5 + 12))
        lisbon.latitude = 38.7223
        lisbon.longitude = -9.1393

        let tokyo = SharedTrip(context: context, title: "Tokyo", destination: "Tokyo, Japan", startDate: day(40), endDate: day(51))
        tokyo.latitude = 35.6762
        tokyo.longitude = 139.6503
        let sushi = SharedItineraryItem(context: context, title: "Tsukiji outer market", kind: .food, dayIndex: 1, startTime: at(41, 7))
        sushi.latitude = 35.6655
        sushi.longitude = 139.7708
        sushi.trip = tokyo

        // Still to arrange: one late, one soon, one whenever, one done.
        let tasks: [(String, TripTaskKind, Int?, Bool)] = [
            ("Book a hotel in Alfama", .hotel, -2, false),
            ("Flight home", .flight, 3, false),
            ("Table for the fado night", .activity, nil, false),
            ("Airport transfer", .transport, nil, true),
        ]
        for (order, sample) in tasks.enumerated() {
            let task = SharedTripTask(title: sample.0, kind: sample.1, due: sample.2.map { TripDay(day($0)) }, trip: lisbon, asOf: now)
            task.sortOrder = Double(order + 1)
            if sample.3 { task.completedAt = now }
        }

        // Somewhere to go one day, a few of every length.
        let wishes: [(String, String, TripLength, Double, Double, String)] = [
            ("Windmills by bike", "Kinderdijk, Netherlands", .quick, 51.8829, 4.6386, "Go when the tulips are out"),
            ("Porto", "Porto, Portugal", .weekend, 41.1579, -8.6291, ""),
            ("Christmas markets", "Strasbourg, France", .weekend, 48.5734, 7.7521, "Early December"),
            ("Bruges", "Bruges, Belgium", .weekend, 51.2093, 3.2247, ""),
            ("Ljubljana", "Ljubljana, Slovenia", .weekend, 46.0569, 14.5058, "Lake Bled is an hour away"),
            ("Hiking in Patagonia", "Patagonia, Chile", .long, -51.7236, -72.4875, "Needs a car"),
        ]
        let wishList = SharedTripWishList(context: context, name: SharedTripWishList.defaultName, asOf: now)
        for (order, sample) in wishes.enumerated() {
            let wish = SharedTripWish(list: wishList, title: sample.0, length: sample.2, asOf: now)
            wish.destination = sample.1
            wish.latitude = sample.3
            wish.longitude = sample.4
            wish.notes = sample.5
            wish.sortOrder = Double(order + 1)
        }

        // Finished.
        let reykjavik = SharedTrip(context: context, title: "Reykjavik", destination: "Reykjavik, Iceland", startDate: day(-60), endDate: day(-55))
        reykjavik.latitude = 64.1466
        reykjavik.longitude = -21.9426
        let lagoon = SharedItineraryItem(context: context, title: "Sky Lagoon", kind: .activity, dayIndex: 2)
        lagoon.latitude = 64.1160
        lagoon.longitude = -21.9422
        lagoon.toggleDone(asOf: day(-58))
        lagoon.trip = reykjavik

        try? context.saveIfNeeded()
    }

    /// The Split face's sample: Sam as a share participant's snapshot row
    /// (on an unshared simulator trip she reads as having left — the state a
    /// row is kept for), Alex without the app, an expense in every split mode,
    /// one before the trip, and a payment.
    private static func seedSplit(on trip: SharedTrip, context: NSManagedObjectContext, at: (Int, Int, Int) -> Date, asOf now: Date) {
        trip.currencyCode = "EUR"
        let me = PersonKey.owner
        let sam = PersonKey.participant(recordName: "_seedSam")
        let samRow = SharedTripPerson(context: context, key: sam, name: "Sam", kind: .participant, asOf: now)
        samRow.trip = trip
        let alexRow = SharedTripPerson(context: context, manualName: "Alex", asOf: now)
        alexRow.sortOrder = 1
        alexRow.trip = trip
        let alex = alexRow.key

        typealias Entry = ExpenseSplit.Entry
        let expenses: [(String, Int64, PersonKey, ExpenseSplit, ExpenseCategory, Date)] = [
            ("Hotel de Russie deposit", 60_000, me, .equal([me, sam]), .stay, at(-30, 10, 0)),
            ("Vatican tickets", 10_200, me, ExpenseSplit(mode: .exact, entries: [Entry(key: me, value: 3_400), Entry(key: sam, value: 3_400), Entry(key: alex, value: 3_400)]), .activity, at(-1, 8, 30)),
            ("Dinner at Da Enzo", 23_640, sam, .equal([me, sam, alex]), .food, at(-1, 21, 0)),
            ("Taxi to Trastevere", 3_800, alex, ExpenseSplit(mode: .shares, entries: [Entry(key: me, value: 2), Entry(key: sam, value: 1), Entry(key: alex, value: 1)]), .transport, at(0, 19, 30)),
            ("Market groceries", 4_560, me, ExpenseSplit(mode: .percent, entries: [Entry(key: me, value: 5_000), Entry(key: sam, value: 3_000), Entry(key: alex, value: 2_000)]), .shopping, at(0, 11, 0)),
            ("Gelato at Giolitti", 1_200, me, .equal([me, alex]), .food, at(0, 16, 0)),
        ]
        for (title, amount, payer, split, category, date) in expenses {
            let expense = SharedTripExpense(context: context, title: title, amountMinor: amount, currencyCode: "EUR", payer: payer, split: split, category: category, spentAt: date, asOf: now)
            expense.trip = trip
        }
        let payment = SharedTripExpense(context: context, title: "Payment", amountMinor: 4_000, currencyCode: "EUR", payer: alex, split: .payment(to: me, amountMinor: 4_000), kind: .payment, spentAt: at(0, 17, 0), asOf: now)
        payment.note = "Cash"
        payment.trip = trip
    }
}
#endif
