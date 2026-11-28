public enum PublishResult: Sendable, Equatable {
    case accepted(DeliveryReport)
    case duplicate
    case closed
}

public extension PublishResult {

    var isAccepted: Bool {
        if case .accepted = self {
            return true
        }
        return false
    }
    
}
