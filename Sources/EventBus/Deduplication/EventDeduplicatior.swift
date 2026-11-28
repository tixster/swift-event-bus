import DequeModule

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

struct EventDeduplicator: Sendable {
    private let capacity: Int
    private var identifiers: Set<UUID> = []
    private var order: Deque<UUID> = []

    init(capacity: Int) {
        precondition(
            capacity > 0,
            "Deduplication capacity must be greater than 0, got \(capacity)"
        )
        self.capacity = capacity
    }

    mutating func insert(_ id: UUID) -> Bool {

        guard identifiers.insert(id).inserted else {
            return false
        }

        order.append(id)

        if order.count > capacity, let oldest = order.popFirst() {
            identifiers.remove(oldest)
        }

        return true

    }

}
