public protocol EventSubscriber: Sendable {

    @discardableResult
    func subscribe<E: Event>(
        to event: E.Type,
        bufferingPolicy: BufferingPolicy?
    ) -> EventSubscription<E>

}

public extension EventSubscriber {

    @discardableResult
    func subscribe<E: Event>(to event: E.Type) -> EventSubscription<E> {
        subscribe(to: event, bufferingPolicy: nil)
    }

    /// Registers immediately and uses the subscriber's default buffering policy.
    func observe<E: Event>(
        _ type: E.Type,
        handler: @escaping @Sendable (EventEnvelope<E>) async -> Void
    ) -> Task<Void, Never> {
        startObservation(subscription: subscribe(to: type), handler: handler)
    }

    /// Registers immediately. Retain the returned task to cancel observation.
    func observe<E: Event>(
        _ type: E.Type,
        bufferingPolicy: BufferingPolicy,
        handler: @escaping @Sendable (EventEnvelope<E>) async -> Void
    ) -> Task<Void, Never> {
        startObservation(
            subscription: subscribe(to: type, bufferingPolicy: bufferingPolicy),
            handler: handler
        )
    }

    /// Consumes events in the calling task and cancels the subscription when consumption ends.
    /// A handler error ends consumption and is propagated to the caller.
    func consume<E: Event>(
        _ type: E.Type,
        bufferingPolicy: BufferingPolicy? = nil,
        handler: nonisolated(nonsending) (EventEnvelope<E>) async throws -> Void
    ) async rethrows {
        try await subscribe(to: type, bufferingPolicy: bufferingPolicy).consume(handler: handler)
    }

}

private extension EventSubscriber {

    func startObservation<E: Event>(
        subscription: EventSubscription<E>,
        handler: @escaping @Sendable (EventEnvelope<E>) async -> Void
    ) -> Task<Void, Never> {
        Task {
            await subscription.consume(handler: handler)
        }
    }

}
