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

    /// Registers in the calling task and waits for one envelope. To register before publishing
    /// from another task, call `subscribe(to:)` synchronously and then await `next()` on it.
    func next<E: Event>(_ type: E.Type) async throws -> EventEnvelope<E>? {
        try await subscribe(to: type, bufferingPolicy: .bufferingOldest(1)).next()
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

    /// Registers immediately and ends after `limit` handler calls or task cancellation.
    /// A zero limit returns an empty task without registering a subscription.
    func observe<E: Event>(
        _ type: E.Type,
        bufferingPolicy: BufferingPolicy? = nil,
        limit: Int,
        handler: @escaping @Sendable (EventEnvelope<E>) async -> Void
    ) -> Task<Void, Never> {
        precondition(limit >= 0, "Observation limit must not be negative")
        guard limit > 0 else { return Task {} }
        return startObservation(
            subscription: subscribe(to: type, bufferingPolicy: bufferingPolicy),
            limit: limit,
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
        limit: Int? = nil,
        handler: @escaping @Sendable (EventEnvelope<E>) async -> Void
    ) -> Task<Void, Never> {
        Task {
            await subscription.consume(limit: limit, handler: handler)
        }
    }

}
