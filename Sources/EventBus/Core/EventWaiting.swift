public enum EventWaitError: Error, Equatable {
    case timedOut
}

@available(macOS 13, iOS 16, tvOS 16, watchOS 9, *)
public extension EventSubscriber {
    /// Registers one subscription for each type and waits for the first completed delivery.
    /// The returned tuple follows the argument order and contains exactly one envelope.
    /// Returns `nil` if there are no types or all streams finish empty.
    func waitForAny<each Payload: Event>(
        _ types: repeat (each Payload).Type,
        timeout: Duration? = nil
    ) async throws -> (repeat EventEnvelope<each Payload>?)? {
        try await waitForAny(repeat each types, timeout: timeout, clock: ContinuousClock())
    }

    /// Waits for one matching type using the supplied clock for the timeout.
    func waitForAny<each Payload: Event>(
        _ types: repeat (each Payload).Type,
        timeout: Duration?,
        clock: some Clock<Duration>
    ) async throws -> (repeat EventEnvelope<each Payload>?)? {
        let waits = EventWaitGroup(repeat subscribe(to: each types, bufferingPolicy: .bufferingOldest(1)))
        guard let winner = try await waits.first(timeout: timeout, clock: clock) else { return nil }
        return .some(winningEnvelopes(winner, for: repeat each types))
    }

    /// Registers one subscription for each type and returns one envelope from each in argument order.
    /// Returns `nil` if a stream finishes empty. An empty list completes with an empty tuple.
    func waitForAll<each Payload: Event>(
        _ types: repeat (each Payload).Type,
        timeout: Duration? = nil
    ) async throws -> (repeat EventEnvelope<each Payload>)? {
        try await waitForAll(repeat each types, timeout: timeout, clock: ContinuousClock())
    }

    /// Waits for every type using the supplied clock for the timeout.
    func waitForAll<each Payload: Event>(
        _ types: repeat (each Payload).Type,
        timeout: Duration?,
        clock: some Clock<Duration>
    ) async throws -> (repeat EventEnvelope<each Payload>)? {
        let waits = EventWaitGroup(repeat subscribe(to: each types, bufferingPolicy: .bufferingOldest(1)))
        guard let received = try await waits.all(timeout: timeout, clock: clock) else { return nil }
        return .some(orderedEnvelopes(received, for: repeat each types))
    }
}

@available(macOS 13, iOS 16, tvOS 16, watchOS 9, *)
public extension EventSubscription {
    /// Races distinct subscriptions and ends all of them. Any ready subscription may win.
    /// The returned tuple contains the winner at its subscription position, with `self` first.
    /// Returns `nil` when all streams finish empty. Throws on timeout or task cancellation.
    func waitForAny<each Other: Event>(
        with others: repeat EventSubscription<each Other>,
        timeout: Duration? = nil
    ) async throws -> (Element?, repeat EventEnvelope<each Other>?)? {
        try await waitForAny(with: repeat each others, timeout: timeout, clock: ContinuousClock())
    }

    /// Races subscriptions using the supplied clock for the timeout.
    func waitForAny<each Other: Event>(
        with others: repeat EventSubscription<each Other>,
        timeout: Duration?,
        clock: some Clock<Duration>
    ) async throws -> (Element?, repeat EventEnvelope<each Other>?)? {
        let waits = EventWaitGroup(self, repeat each others)
        guard let winner = try await waits.first(timeout: timeout, clock: clock) else { return nil }
        return .some(winningEnvelopes(winner, for: Payload.self, repeat (each Other).self))
    }

    /// Reads one envelope from each distinct subscription and ends them all.
    /// The returned tuple follows subscription order, with `self` first.
    /// Returns `nil` if a stream finishes empty. Throws on timeout or task cancellation.
    func waitForAll<each Other: Event>(
        with others: repeat EventSubscription<each Other>,
        timeout: Duration? = nil
    ) async throws -> (Element, repeat EventEnvelope<each Other>)? {
        try await waitForAll(with: repeat each others, timeout: timeout, clock: ContinuousClock())
    }

    /// Waits for every subscription using the supplied clock for the timeout.
    func waitForAll<each Other: Event>(
        with others: repeat EventSubscription<each Other>,
        timeout: Duration?,
        clock: some Clock<Duration>
    ) async throws -> (Element, repeat EventEnvelope<each Other>)? {
        let waits = EventWaitGroup(self, repeat each others)
        guard let received = try await waits.all(timeout: timeout, clock: clock) else { return nil }
        return .some(orderedEnvelopes(received, for: Payload.self, repeat (each Other).self))
    }
}

private struct IndexedEnvelope: Sendable {
    let index: Int
    let value: any Sendable

    func envelope<E: Event>(as _: E.Type) -> EventEnvelope<E> {
        // Each position is registered and reconstructed using the same event type.
        value as! EventEnvelope<E>
    }
}

private func winningEnvelopes<each Payload: Event>(
    _ winner: IndexedEnvelope,
    for types: repeat (each Payload).Type
) -> (repeat EventEnvelope<each Payload>?) {
    func envelope<E: Event>(for type: E.Type, at position: inout Int) -> EventEnvelope<E>? {
        defer { position += 1 }
        return position == winner.index ? winner.envelope(as: type) : nil
    }

    var position = 0
    return (repeat envelope(for: each types, at: &position))
}

private func orderedEnvelopes<each Payload: Event>(
    _ received: [IndexedEnvelope?],
    for types: repeat (each Payload).Type
) -> (repeat EventEnvelope<each Payload>) {
    func envelope<E: Event>(for type: E.Type, at position: inout Int) -> EventEnvelope<E> {
        defer { position += 1 }
        // Every subscription delivered, so every position has an envelope.
        return received[position]!.envelope(as: type)
    }

    var position = 0
    return (repeat envelope(for: each types, at: &position))
}

private struct EventWaiter: Sendable {
    let identity: ObjectIdentifier
    let next: @Sendable () async throws -> (any Sendable)?
    let cancel: @Sendable () -> Void

    init<E: Event>(_ subscription: EventSubscription<E>) {
        identity = ObjectIdentifier(subscription)
        next = { try await subscription.next().map { $0 as any Sendable } }
        cancel = { subscription.cancel() }
    }
}

@available(macOS 13, iOS 16, tvOS 16, watchOS 9, *)
private struct EventWaitGroup: Sendable {
    private let waiters: [EventWaiter]

    // Expand the pack synchronously before entering the async wait group.
    init<each Payload: Event>(_ subscriptions: repeat EventSubscription<each Payload>) {
        var waiters: [EventWaiter] = []
        repeat waiters.append(EventWaiter(each subscriptions))
        self.waiters = waiters
    }

    func first(timeout: Duration?, clock: some Clock<Duration>) async throws -> IndexedEnvelope? {
        try await run(timeout: timeout, clock: clock) { group in
            for _ in waiters {
                if let completed = try await group.next(), let completed { return completed }
            }
            return nil
        }
    }

    func all(timeout: Duration?, clock: some Clock<Duration>) async throws -> [IndexedEnvelope?]? {
        try await run(timeout: timeout, clock: clock) { group in
            var envelopes = [IndexedEnvelope?](repeating: nil, count: waiters.count)
            for _ in waiters {
                guard let completed = try await group.next(), let completed else { return nil }
                envelopes[completed.index] = completed
            }
            return envelopes
        }
    }

    private func run<Result: Sendable>(
        timeout: Duration?,
        clock: some Clock<Duration>,
        operation: nonisolated(nonsending) (inout ThrowingTaskGroup<IndexedEnvelope?, any Error>) async throws -> Result
    ) async throws -> Result {
        defer { waiters.forEach { $0.cancel() } }
        try Task.checkCancellation()
        precondition(Set(waiters.map(\.identity)).count == waiters.count, "Waiting requires distinct subscriptions")
        let deadline = waiters.isEmpty ? nil : timeout.map { clock.now.advanced(by: $0) }
        if let deadline, deadline <= clock.now { throw EventWaitError.timedOut }

        return try await withThrowingTaskGroup(of: IndexedEnvelope?.self) { group in
            defer { group.cancelAll() }
            for (index, waiter) in waiters.enumerated() {
                group.addTask {
                    try await waiter.next().map { IndexedEnvelope(index: index, value: $0) }
                }
            }
            if let deadline {
                group.addTask {
                    try await clock.sleep(until: deadline, tolerance: nil)
                    throw EventWaitError.timedOut
                }
            }
            let result = try await operation(&group)
            try Task.checkCancellation()
            return result
        }
    }
}
