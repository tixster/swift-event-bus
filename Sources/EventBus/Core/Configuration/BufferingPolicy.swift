public enum BufferingPolicy: Sendable, Equatable {
    case unbounded
    case bufferingNewest(_ capacity: Int)
    case bufferingOldest(_ capacity: Int)
}

extension BufferingPolicy {

    var capacity: Int? {
        switch self {
        case .unbounded: nil
        case .bufferingNewest(let capacity), .bufferingOldest(let capacity): capacity
        }
    }

    func resolveAsyncStream<Element>() -> AsyncStream<Element>.Continuation.BufferingPolicy {
        switch self {
        case .unbounded: .unbounded
        case .bufferingNewest(let capacity): .bufferingNewest(capacity)
        case .bufferingOldest(let capacity): .bufferingOldest(capacity)
        }
    }

}
