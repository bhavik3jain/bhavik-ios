import Foundation

/// A day in as few words as it takes: "Yesterday", "Wednesday", "Dec 4".
enum RecipeDay {
    static func name(_ date: Date, asOf now: Date = .now, calendar: Calendar = .current) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        switch days {
        case 0: return "Today"
        case 1: return "Yesterday"
        case -1: return "Tomorrow"
        // Six days either way: seven ago has today's name.
        case 2...6, -6 ... -2: return format("EEEE", date, calendar)
        default:
            let isSameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
            return format(isSameYear ? "MMMd" : "yMMMd", date, calendar)
        }
    }

    /// The same inside a sentence: "Last cooked yesterday", "on Wednesday".
    static func inSentence(_ date: Date, asOf now: Date = .now, calendar: Calendar = .current) -> String {
        let name = name(date, asOf: now, calendar: calendar)
        return ["Today", "Yesterday", "Tomorrow"].contains(name) ? name.lowercased() : "on \(name)"
    }

    private static func format(_ template: String, _ date: Date, _ calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = calendar.locale ?? .current
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter.string(from: date)
    }
}
