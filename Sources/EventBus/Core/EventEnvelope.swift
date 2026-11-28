#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

public struct EventEnvelope<Payload: Event>: Sendable {
    public let id: UUID
    public let timestamp: Date
    public let correlationID: UUID
    public let causationID: UUID?
    public let metadata: [String: String]
    public let context: EventContextValues
    public let payload: Payload

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        correlationID: UUID? = EventContext.correlationID,
        causationID: UUID? = EventContext.currentEventID,
        metadata: [String : String] = [:],
        context: EventContextValues = EventContext.values,
        payload: Payload
    ) {
        self.id = id
        self.timestamp = timestamp
        self.correlationID = correlationID ?? id
        self.causationID = causationID
        self.metadata = metadata
        self.context = context
        self.payload = payload
    }

}

public extension EventEnvelope {

    var eventName: String { Payload.eventName }

}

public extension EventEnvelope {

    func withContext<Result>(
        operation: nonisolated(nonsending) () async throws -> Result
    ) async rethrows -> Result {
        try await EventContext.$currentEventID.withValue(id) {
            try await EventContext.$correlationID.withValue(correlationID) {
                try await EventContext.$values.withValue(context) {
                    try await operation()
                }
            }
        }
    }

}
