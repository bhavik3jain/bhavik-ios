import Foundation

/// A kitchen timer, as the moment it was started rather than a count going
/// down. Everything on screen is worked out from the clock, so it's right
/// after the phone has been locked, the app closed, or cooking mode shut and
/// opened again; there is nothing to keep ticking.
///
/// "3-4 mins" rings twice, at 3 and again at 4.
public struct CookTimer: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    /// The recipe's object ID, as a string: where a tap on its notification goes.
    public let recipeURI: String
    public let recipeName: String
    /// Which time on which line of which way, so the line can find its timer.
    public let place: String
    /// The line it was started from, word for word.
    public let lineText: String
    /// The time as typed: "3-4 mins".
    public let label: String
    public let time: RecipeTime
    /// Moved later by every pause, by as long as the pause was.
    public private(set) var startedAt: Date
    public private(set) var pausedAt: Date?

    public init(
        id: UUID = UUID(),
        recipeURI: String,
        recipeName: String,
        place: String,
        lineText: String,
        label: String,
        time: RecipeTime,
        startedAt: Date
    ) {
        self.id = id
        self.recipeURI = recipeURI
        self.recipeName = recipeName
        self.place = place
        self.lineText = lineText
        self.label = label
        self.time = time
        self.startedAt = startedAt
    }

    /// How far in it rings, soonest first.
    public var rings: [TimeInterval] {
        time.isRange ? [TimeInterval(time.minSeconds), TimeInterval(time.maxSeconds)] : [TimeInterval(time.maxSeconds)]
    }

    public var length: TimeInterval { TimeInterval(time.maxSeconds) }
    public var isPaused: Bool { pausedAt != nil }

    // MARK: - Asking the clock

    public func elapsed(asOf now: Date = .now) -> TimeInterval {
        min(max((pausedAt ?? now).timeIntervalSince(startedAt), 0), length)
    }

    public func isFinished(asOf now: Date = .now) -> Bool { elapsed(asOf: now) >= length }

    /// The ring it's counting down to. Nil once the last has gone.
    public func nextRing(asOf now: Date = .now) -> (index: Int, at: TimeInterval)? {
        let elapsed = elapsed(asOf: now)
        return rings.enumerated().first { $0.element > elapsed }.map { ($0.offset, $0.element) }
    }

    /// Seconds to the next ring, rounded up: it says 0:00 when it rings, not
    /// for the whole second before.
    public func remaining(asOf now: Date = .now) -> Int {
        guard let next = nextRing(asOf: now) else { return 0 }
        return Int((next.at - elapsed(asOf: now)).rounded(.up))
    }

    /// 0 to 1, along the whole of it.
    public func progress(asOf now: Date = .now) -> Double {
        length > 0 ? elapsed(asOf: now) / length : 1
    }

    /// When each ring still to come will sound. None while it's paused.
    public func ringDates(after now: Date = .now) -> [(index: Int, date: Date)] {
        guard !isPaused else { return [] }
        return rings.enumerated()
            .map { (index: $0.offset, date: startedAt.addingTimeInterval($0.element)) }
            .filter { $0.date > now }
    }

    /// Long over, so not worth showing to someone opening cooking mode again.
    public func isStale(asOf now: Date = .now) -> Bool {
        !isPaused && now.timeIntervalSince(startedAt) > length + Self.keptAfterRinging
    }
    static let keptAfterRinging: TimeInterval = 30 * 60

    // MARK: - Changing it

    public mutating func pause(asOf now: Date = .now) {
        guard pausedAt == nil, !isFinished(asOf: now) else { return }
        pausedAt = now
    }

    public mutating func resume(asOf now: Date = .now) {
        guard let pausedAt else { return }
        startedAt += max(now.timeIntervalSince(pausedAt), 0)
        self.pausedAt = nil
    }
}

/// Which time of which line of which way a timer was started from, as the one
/// string a timer keeps (`CookTimer.place`).
struct CookTimerPlace: Equatable, Sendable {
    /// The way's object ID, as a string.
    let way: String
    /// The line's number in the note.
    let line: Int
    /// Which of the line's times, from zero.
    let mark: Int

    init(way: String, line: Int, mark: Int) {
        self.way = way
        self.line = line
        self.mark = mark
    }

    init?(_ string: String) {
        let parts = string.split(separator: "#", omittingEmptySubsequences: false)
        guard parts.count == 3, let line = Int(parts[1]), let mark = Int(parts[2]) else { return nil }
        self.init(way: String(parts[0]), line: line, mark: mark)
    }

    var string: String { "\(way)#\(line)#\(mark)" }
}

/// A timer's figures in words and on a clock face.
enum CookClock {
    /// "1:14", "12:00", "1:30:00".
    static func face(_ seconds: Int) -> String {
        let seconds = max(seconds, 0)
        let rest = String(format: "%02d", seconds % 60)
        guard seconds >= 3_600 else { return "\(seconds / 60):\(rest)" }
        return "\(seconds / 3_600):\(String(format: "%02d", seconds % 3_600 / 60)):\(rest)"
    }

    /// "4 mins", "1 hour", "1 hour 30 mins", under the bar.
    static func short(_ seconds: Int) -> String {
        parts(seconds, hour: ("hour", "hours"), minute: ("min", "mins"), second: ("sec", "secs"))
    }

    /// "4 minutes", for a notification and for VoiceOver.
    static func long(_ seconds: Int) -> String {
        parts(seconds, hour: ("hour", "hours"), minute: ("minute", "minutes"), second: ("second", "seconds"))
    }

    /// "3" beside "4 mins": the earlier ring without its unit, when the two
    /// share one.
    static func mark(_ time: RecipeTime) -> String {
        for size in [3_600, 60, 1] where time.minSeconds % size == 0 && time.maxSeconds % size == 0 && time.minSeconds >= size {
            return size == 3_600 || time.maxSeconds < 3_600 ? "\(time.minSeconds / size)" : short(time.minSeconds)
        }
        return short(time.minSeconds)
    }

    private static func parts(_ seconds: Int, hour: (String, String), minute: (String, String), second: (String, String)) -> String {
        var parts: [String] = []
        func add(_ count: Int, _ unit: (String, String)) {
            if count > 0 { parts.append("\(count) \(count == 1 ? unit.0 : unit.1)") }
        }
        add(seconds / 3_600, hour)
        add(seconds % 3_600 / 60, minute)
        add(seconds % 60, second)
        return parts.isEmpty ? "0 \(second.1)" : parts.joined(separator: " ")
    }
}
