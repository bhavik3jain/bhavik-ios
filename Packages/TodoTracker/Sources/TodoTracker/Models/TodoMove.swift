import Foundation

/// The places the Move menu offers.
enum TodoMove: Hashable, Identifiable {
    case today(TodoDay)
    case tomorrow(TodoDay)
    /// Another day of this week, by name.
    case thisWeek(TodoDay)
    case nextWeek(TodoDay)
    case chooseDate
    case someday

    var id: Self { self }

    /// Every place but the one it's in now.
    static func options(for current: TodoDay?, today: TodoDay, calendar: Calendar = .current) -> [TodoMove] {
        let week = TodoWeek(containing: today, calendar: calendar)
        let tomorrow = today.adding(days: 1)
        // Monday's to-do goes to next Monday; one with no day, to the start of
        // next week.
        let sameWeekday = current.map { current in week.next.days.first { $0.weekday == current.weekday } } ?? nil

        var options: [TodoMove] = [.today(today), .tomorrow(tomorrow)]
        options += week.days.filter { $0 > tomorrow }.map { .thisWeek($0) }
        options.append(.nextWeek(sameWeekday ?? week.next.start))
        options = options.filter { $0.day != current }
        options.append(.chooseDate)
        if current != nil { options.append(.someday) }
        return options
    }

    /// nil for the two that aren't a day.
    var day: TodoDay? {
        switch self {
        case .today(let day), .tomorrow(let day), .thisWeek(let day), .nextWeek(let day): day
        case .chooseDate, .someday: nil
        }
    }

    func title(calendar: Calendar = .current, locale: Locale = .current) -> String {
        switch self {
        case .today: "Today"
        case .tomorrow: "Tomorrow"
        case .thisWeek(let day): TodoDayText.weekday(day, calendar: calendar, locale: locale)
        case .nextWeek: "Next Week"
        case .chooseDate: "Choose a Date…"
        case .someday: "At Some Point"
        }
    }

    var symbolName: String {
        switch self {
        case .today: "sun.max"
        case .tomorrow: "sunrise"
        case .thisWeek: "calendar"
        case .nextWeek: "calendar.badge.plus"
        case .chooseDate: "calendar.badge.clock"
        case .someday: "tray"
        }
    }
}
