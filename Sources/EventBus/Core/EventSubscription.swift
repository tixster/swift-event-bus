#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

public final class EventSubscription<Payload: Event>: AsyncSequence, Sendable {
    public typealias Element = EventEnvelope<Payload>

    public struct AsyncIterator: AsyncIteratorProtocol {
        private let subscription: EventSubscription
        private var iterator: AsyncStream<Element>.Iterator

        fileprivate init(subscription: EventSubscription) {
            self.subscription = subscription
            self.iterator = subscription.stream.makeAsyncIterator()
        }

        @concurrent
        public mutating func next() async -> Element? {
            defer { withExtendedLifetime(subscription, {}) }
            return await iterator.next()
        }
    }

    public let id: UUID
    private let stream: AsyncStream<Element>
    private let instrumentation: EventOperationInstrumentation?
    private let cancellation: @Sendable () -> Void

    init(
        id: UUID,
        stream: AsyncStream<Element>,
        instrumentation: EventOperationInstrumentation? = nil,
        cancellation: @Sendable @escaping () -> Void
    ) {
        self.id = id
        self.stream = stream
        self.instrumentation = instrumentation
        self.cancellation = cancellation
    }

    deinit { cancellation() }

}

public extension EventSubscription {

    /// Creates a subscription for a custom event source and a continuation for sending events.
    /// Cancelling the subscription finishes the stream.
    static func makeStream(
        bufferingPolicy: BufferingPolicy = EventBusConfiguration.default.defaultBufferingPolicy
    ) -> (subscription: EventSubscription<Payload>, continuation: AsyncStream<Element>.Continuation) {
        let (stream, continuation) = AsyncStream<Element>.makeStream(
            bufferingPolicy: bufferingPolicy.resolveAsyncStream()
        )
        let subscription = EventSubscription(id: UUID(), stream: stream) {
            continuation.finish()
        }
        return (subscription, continuation)
    }

    func makeAsyncIterator() -> AsyncIterator {
        AsyncIterator(subscription: self)
    }

    /// Consumes the first available envelope and ends the subscription.
    /// Returns `nil` if the stream finishes empty and throws `CancellationError` on task cancellation.
    func next() async throws -> Element? {
        defer { cancel() }
        try Task.checkCancellation()
        var iterator = makeAsyncIterator()
        let envelope = await iterator.next()
        try Task.checkCancellation()
        return envelope
    }

    /// Runs one handler with the envelope's context and this subscription's instrumentation.
    /// The caller controls iteration and cancellation.
    func handle<Result>(
        _ envelope: Element,
        operation: nonisolated(nonsending) (Element) async throws -> Result
    ) async rethrows -> Result {
        if let instrumentation {
            return try await instrumentation.handle(envelope, operation: operation)
        }
        return try await envelope.withContext {
            try await operation(envelope)
        }
    }

    /// Consumes this subscription in the calling task, restoring context for each handler call.
    /// Enabled instrumentation covers each handler, and the subscription ends when consumption exits.
    func consume(
        handler: nonisolated(nonsending) (Element) async throws -> Void
    ) async rethrows {
        try await consume(limit: nil, handler: handler)
    }

    internal func consume(
        limit: Int?,
        handler: nonisolated(nonsending) (Element) async throws -> Void
    ) async rethrows {
        defer { cancel() }
        var remaining = limit
        for await envelope in self {
            guard !Task.isCancelled else { break }
            try await handle(envelope, operation: handler)
            if let current = remaining {
                if current == 1 { break }
                remaining = current - 1
            }
        }
    }

    func cancel() {
        cancellation()
    }

}
