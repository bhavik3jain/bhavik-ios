public enum MuscleGroup: String, CaseIterable, Codable, Sendable {
    case chest
    case back
    case shoulders
    case biceps
    case triceps
    case legs
    case glutes
    case core
    case fullBody
    /// Not a muscle, but where a run belongs in the library, and what makes an
    /// exercise one that's logged by distance and time (`Exercise.isCardio`).
    /// A build from before it reads it as Full Body.
    case cardio

    public var displayName: String {
        switch self {
        case .chest: "Chest"
        case .back: "Back"
        case .shoulders: "Shoulders"
        case .biceps: "Biceps"
        case .triceps: "Triceps"
        case .legs: "Legs"
        case .glutes: "Glutes"
        case .core: "Core"
        case .fullBody: "Full Body"
        case .cardio: "Cardio"
        }
    }
}
