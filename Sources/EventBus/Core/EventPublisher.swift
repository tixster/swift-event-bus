public protocol EventPublisher: Sendable {
    @discardableResult
    func publish<E: Event>(
        _ envelope: EventEnvelope<E>
    ) -> PublishResult
}

public extension EventPublisher {

    @discardableResult
    func publish<E: Event>(
        _ event: E,
        metadata: [String: String] = [:]
    ) -> PublishResult {
        publish(EventEnvelope(metadata: metadata, payload: event))
    }
    
}
