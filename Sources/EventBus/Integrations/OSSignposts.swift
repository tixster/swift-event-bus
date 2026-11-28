#if OSSignposts && canImport(Darwin) && canImport(os)
    public import os

    /// Measures synchronous publication, including the configured publisher's observers.
    public struct SignpostedEventPublisher: EventPublisher {
        private let publisher: any EventPublisher
        private let signposter: OSSignposter

        public init(
            publisher: any EventPublisher,
            signposter: OSSignposter = OSSignposter(
                subsystem: "swift-event-bus",
                category: "EventBus"
            )
        ) {
            self.publisher = publisher
            self.signposter = signposter
        }

        @discardableResult
        public func publish<E: Event>(_ envelope: EventEnvelope<E>) -> PublishResult {
            signposter.withEventPublicationInterval {
                publisher.publish(envelope)
            }
        }
    }

    /// Measures processing across suspension points and restores the envelope's event context.
    public struct SignpostedEventHandler: Sendable {
        private let signposter: OSSignposter

        public init(
            signposter: OSSignposter = OSSignposter(subsystem: "swift-event-bus", category: "EventBus")
        ) {
            self.signposter = signposter
        }

        public nonisolated(nonsending) func handle<E: Event, Result>(
            _ envelope: EventEnvelope<E>,
            operation: (EventEnvelope<E>) async throws -> Result
        ) async rethrows -> Result {
            try await signposter.withEventHandlingInterval {
                try await envelope.withContext { try await operation(envelope) }
            }
        }
    }

    extension OSSignposter {
        func withEventPublicationInterval<Result>(_ operation: () -> Result) -> Result {
            guard isEnabled else { return operation() }
            let state = beginInterval("EventBus.publish", id: makeSignpostID())
            defer { endInterval("EventBus.publish", state) }
            return operation()
        }

        nonisolated(nonsending) func withEventHandlingInterval<Result>(
            _ operation: nonisolated(nonsending) () async throws -> Result
        ) async rethrows -> Result {
            let state =
                isEnabled
                ? beginInterval("EventBus.handle", id: makeSignpostID())
                : nil
            defer {
                if let state { endInterval("EventBus.handle", state) }
            }
            return try await operation()
        }
    }
#endif
