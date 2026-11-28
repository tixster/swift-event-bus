public enum DeduplicationPolicy: Sendable, Equatable {
    case disabled
    case lastEvents(_ capacity: Int)
}
