import Foundation

/// Everything a timer's clock says at one moment, in words and figures, so the
/// screen only has to place them.
struct CookTimerFace: Equatable, Sendable {
    enum State: Equatable, Sendable {
        /// Not started yet.
        case waiting
        case running, paused, finished
    }

    let state: State
    /// "1:14", to the next ring.
    let clock: String
    /// "until 3 mins", "paused", "4 mins are up".
    let caption: String
    /// 0 to 1, along all of it.
    let progress: Double
    /// Where the first of two rings falls along the bar, and what's written there.
    let tick: Double?
    let tickLabel: String?
    /// "4 mins", at the end of the bar.
    let longest: String
    /// For VoiceOver: "1 minute 14 seconds until 3 minutes".
    let spoken: String

    init(waiting time: RecipeTime) {
        self.init(
            state: .waiting, time: time, seconds: time.minSeconds, progress: 0,
            caption: time.isRange ? "rings twice" : "",
            spoken: "\(time.spokenDuration) timer, not started"
        )
    }

    init(_ timer: CookTimer, asOf now: Date = .now) {
        let time = timer.time
        guard let next = timer.nextRing(asOf: now) else {
            let isOne = [1, 60, 3_600].contains(time.maxSeconds)
            self.init(
                state: .finished, time: time, seconds: 0, progress: 1,
                caption: "\(CookClock.short(time.maxSeconds)) \(isOne ? "is" : "are") up",
                spoken: "\(CookClock.long(time.maxSeconds)) \(isOne ? "is" : "are") up"
            )
            return
        }
        let left = timer.remaining(asOf: now)
        let until = Int(next.at)
        // Between the two rings, the first has gone: say so, it's the moment
        // to look in the pan.
        let caption = timer.isPaused ? "paused"
            : next.index > 0 ? "\(CookClock.short(time.minSeconds)) up, until \(CookClock.short(until))"
            : "until \(CookClock.short(until))"
        self.init(
            state: timer.isPaused ? .paused : .running, time: time, seconds: left,
            progress: timer.progress(asOf: now), caption: caption,
            spoken: "\(CookClock.long(left)) until \(CookClock.long(until))\(timer.isPaused ? ", paused" : "")"
        )
    }

    private init(state: State, time: RecipeTime, seconds: Int, progress: Double, caption: String, spoken: String) {
        self.state = state
        clock = CookClock.face(seconds)
        self.caption = caption
        self.progress = progress
        tick = time.isRange ? Double(time.minSeconds) / Double(time.maxSeconds) : nil
        tickLabel = time.isRange ? CookClock.mark(time) : nil
        longest = CookClock.short(time.maxSeconds)
        self.spoken = spoken
    }
}
