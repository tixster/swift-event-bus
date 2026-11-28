#if Tracing
    public import Tracing
    #if canImport(FoundationEssentials)
        import FoundationEssentials
    #else
        import Foundation
    #endif

    private enum TracingContextKey: EventContextKey {
        typealias Value = InstrumentationContext
    }

    public extension EventContextValues {
        var serviceContext: InstrumentationContext? {
            get { self[TracingContextKey.self] }
            set { self[TracingContextKey.self] = newValue }
        }
    }

    public struct TracingEventPublisher: EventPublisher {

        private let publisher: any EventPublisher

        public init(publisher: any EventPublisher) {
            self.publisher = publisher
        }

        @discardableResult
        public func publish<E: Event>(_ envelope: EventEnvelope<E>) -> PublishResult {
            EventTracing.publish(envelope) {
                publisher.publish($0)
            }
        }

    }

    public struct TracingEventHandler: Sendable {
        public init() {}

        public func handle<E: Event, Result: Sendable>(
            _ envelope: EventEnvelope<E>,
            name: String,
            operation: nonisolated(nonsending) (E) async throws -> Result
        ) async rethrows -> Result {
            try await EventTracing.handle(envelope, name: name) {
                try await operation($0.payload)
            }
        }
    }

    enum EventTracing {
        static func publish<E: Event>(
            _ envelope: EventEnvelope<E>,
            operation: (EventEnvelope<E>) -> PublishResult
        ) -> PublishResult {
            let span = startSpan(
                "event.publish",
                context: InstrumentationContext.current ?? envelope.context.serviceContext ?? .topLevel,
                ofKind: .producer
            )
            defer { span.end() }
            span.attributes["event.id"] = envelope.id.uuidString
            span.attributes["event.name"] = envelope.eventName

            let traceEnvelope = envelope.withServiceContext(span.context)
            return InstrumentationContext.$current.withValue(span.context) {
                operation(traceEnvelope)
            }
        }

        static func handle<E: Event, Result>(
            _ envelope: EventEnvelope<E>,
            name: String,
            operation: nonisolated(nonsending) (EventEnvelope<E>) async throws -> Result
        ) async rethrows -> Result {
            let span = startSpan(
                name,
                context: envelope.context.serviceContext ?? InstrumentationContext.current ?? .topLevel,
                ofKind: .consumer
            )
            defer { span.end() }
            span.attributes["event.id"] = envelope.id.uuidString
            span.attributes["event.name"] = envelope.eventName

            let traceEnvelope = envelope.withServiceContext(span.context)
            return try await InstrumentationContext.$current.withValue(span.context) {
                try await traceEnvelope.withContext {
                    do {
                        return try await operation(traceEnvelope)
                    } catch {
                        if !(error is CancellationError) {
                            span.recordError(error)
                        }
                        throw error
                    }
                }
            }
        }
    }

    private extension EventEnvelope {
        func withServiceContext(_ serviceContext: InstrumentationContext) -> Self {
            var context = context
            context.serviceContext = serviceContext
            return Self(
                id: id,
                timestamp: timestamp,
                correlationID: correlationID,
                causationID: causationID,
                metadata: metadata,
                context: context,
                payload: payload
            )
        }
    }
#endif
