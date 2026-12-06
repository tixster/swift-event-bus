#if OSSignposts && canImport(Darwin) && canImport(os)
    public import os
#endif

/// Diagnostics enabled for an individual event bus.
public struct EventBusInstrumentation: Sendable {
    private let kind: Kind

    public static func logging(_ logger: any EventLogger = DefaultLogger()) -> Self {
        Self(kind: .logging(logger))
    }

    /// Receives lifecycle and delivery notifications. Add one entry per observer.
    public static func observer(_ observer: any EventBusObserver) -> Self {
        Self(kind: .observer(observer))
    }

    #if Metrics
        public static let metrics = Self(kind: .metrics)
    #endif

    #if OSSignposts && canImport(Darwin) && canImport(os)
        public static func signposts(
            _ signposter: OSSignposter = OSSignposter(subsystem: "swift-event-bus", category: "EventBus")
        ) -> Self {
            Self(kind: .signposts(signposter))
        }
    #endif

    #if Tracing
        public static let tracing = Self(kind: .tracing)
    #endif

    private enum Kind: Sendable {
        case logging(any EventLogger)
        case observer(any EventBusObserver)

        #if Metrics
            case metrics
        #endif

        #if OSSignposts && canImport(Darwin) && canImport(os)
            case signposts(OSSignposter)
        #endif

        #if Tracing
            case tracing
        #endif
    }
}

extension EventBusInstrumentation {
    static func resolve(
        _ options: [Self],
        observer: (any EventBusObserver)?
    ) -> (observer: (any EventBusObserver)?, operations: EventOperationInstrumentation?) {
        var observers = observer.map { [$0] } ?? []
        var operations = EventOperationInstrumentation()
        #if Metrics
            var metricsEnabled = false
        #endif

        for option in options {
            switch option.kind {
            case .logging(let logger):
                observers.append(LoggingEventBusObserver(logger: logger))
            case .observer(let observer):
                observers.append(observer)
            #if Metrics
                case .metrics:
                    if !metricsEnabled {
                        observers.append(MetricsEventBusObserver())
                        metricsEnabled = true
                    }
            #endif
            #if OSSignposts && canImport(Darwin) && canImport(os)
                case .signposts(let signposter):
                    operations.signposter = signposter
            #endif
            #if Tracing
                case .tracing:
                    operations.tracing = true
            #endif
            }
        }

        let combinedObserver: (any EventBusObserver)? =
            switch observers.count {
            case 0: nil
            case 1: observers[0]
            default: CompositeEventBusObserver(observers: observers)
            }
        return (combinedObserver, operations.isEnabled ? operations : nil)
    }
}

struct EventOperationInstrumentation: Sendable {
    #if OSSignposts && canImport(Darwin) && canImport(os)
        var signposter: OSSignposter?
    #endif
    #if Tracing
        var tracing = false
    #endif

    var isEnabled: Bool {
        #if OSSignposts && canImport(Darwin) && canImport(os)
            if signposter != nil { return true }
        #endif
        #if Tracing
            return tracing
        #else
            return false
        #endif
    }

    func publish<E: Event>(
        _ envelope: EventEnvelope<E>,
        operation: (EventEnvelope<E>) -> PublishResult
    ) -> PublishResult {
        #if OSSignposts && canImport(Darwin) && canImport(os)
            if let signposter {
                return signposter.withEventPublicationInterval {
                    publishTracing(envelope, operation: operation)
                }
            }
        #endif
        return publishTracing(envelope, operation: operation)
    }

    func handle<E: Event, Result>(
        _ envelope: EventEnvelope<E>,
        operation: nonisolated(nonsending) (EventEnvelope<E>) async throws -> Result
    ) async rethrows -> Result {
        #if OSSignposts && canImport(Darwin) && canImport(os)
            if let signposter {
                return try await signposter.withEventHandlingInterval {
                    try await handleTracing(envelope, operation: operation)
                }
            }
        #endif
        return try await handleTracing(envelope, operation: operation)
    }

    private func publishTracing<E: Event>(
        _ envelope: EventEnvelope<E>,
        operation: (EventEnvelope<E>) -> PublishResult
    ) -> PublishResult {
        #if Tracing
            if tracing {
                return EventTracing.publish(envelope, operation: operation)
            }
        #endif
        return operation(envelope)
    }

    private func handleTracing<E: Event, Result>(
        _ envelope: EventEnvelope<E>,
        operation: nonisolated(nonsending) (EventEnvelope<E>) async throws -> Result
    ) async rethrows -> Result {
        #if Tracing
            if tracing {
                return try await EventTracing.handle(envelope, name: "event.consume", operation: operation)
            }
        #endif
        return try await envelope.withContext {
            try await operation(envelope)
        }
    }
}
