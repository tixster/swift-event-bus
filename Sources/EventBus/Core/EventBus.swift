#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

public protocol EventBusProtocol: EventPublisher, EventSubscriber {}

public final class EventBus: EventBusProtocol {

    private enum Delivery {
        case enqueued
        case dropped(UUID)
        case terminated
    }

    private struct Subscriber: Sendable {
        let id: UUID
        let eventName: String
        let yield: @Sendable (any Sendable) -> Delivery
        let finish: @Sendable () -> Void
    }

    private struct State: Sendable {
        var topics: [ObjectIdentifier: [UUID: Subscriber]] = [:]
        var deduplicator: EventDeduplicator?
        var closed: Bool = false
    }

    private enum Publication: Sendable {
        case accepted(subscribers: [Subscriber])
        case duplicate
        case closed
    }

    private let state: AdaptiveLock<State>
    private let configuration: EventBusConfiguration
    private let observer: any EventBusObserver?
    private let operationInstrumentation: EventOperationInstrumentation?

    public convenience init(
        configuration: EventBusConfiguration = .default,
        observer: any EventBusObserver? = nil
    ) {
        self.init(configuration: configuration, observer: observer, instrumentation: [])
    }

    public init(
        configuration: EventBusConfiguration = .default,
        observer: any EventBusObserver? = nil,
        instrumentation: [EventBusInstrumentation] = []
    ) {
        let diagnostics = EventBusInstrumentation.resolve(instrumentation, observer: observer)
        self.configuration = configuration
        self.observer = diagnostics.observer
        operationInstrumentation = diagnostics.operations
        let deduplicator: EventDeduplicator? =
            switch configuration.deduplication {
            case .disabled: nil
            case .lastEvents(let capacity): EventDeduplicator(capacity: capacity)
            }
        state = AdaptiveLock(State(deduplicator: deduplicator))
    }

    deinit {
        close()?.forEach { $0.finish() }
    }

    public convenience init(deduplication: DeduplicationPolicy) {
        self.init(configuration: EventBusConfiguration(deduplication: deduplication))
    }

    @discardableResult
    public func publish<E: Event>(_ envelope: EventEnvelope<E>) -> PublishResult {
        if let operationInstrumentation {
            return operationInstrumentation.publish(envelope, operation: deliver)
        }
        return deliver(envelope)
    }

    private func deliver<E: Event>(_ envelope: EventEnvelope<E>) -> PublishResult {
        let topic = ObjectIdentifier(E.self)
        let name = envelope.eventName
        let publication: Publication = state.withLock { state in
            guard !state.closed else { return .closed }
            guard state.deduplicator?.insert(envelope.id) != false else {
                return .duplicate
            }
            return .accepted(subscribers: state.topics[topic].map { Array($0.values) } ?? [])
        }
        switch publication {
        case .closed:
            observer?.record(.rejected(eventID: envelope.id, eventName: name))
            return .closed
        case .duplicate:
            observer?.record(.duplicate(eventID: envelope.id, eventName: name))
            return .duplicate
        case let .accepted(subscribers):
            var enqueued: Int = .zero
            var unrecordedDrops: Int = .zero
            var drops: [(event: UUID, subscriber: UUID)] = []
            var terminated: Int = .zero
            subscribers.forEach { subscriber in
                switch subscriber.yield(envelope) {
                case .enqueued: enqueued += 1
                case let .dropped(id):
                    if observer != nil {
                        drops.append((id, subscriber.id))
                    } else {
                        unrecordedDrops += 1
                    }
                case .terminated: terminated += 1
                }
            }
            let report = DeliveryReport(
                subscribers: subscribers.count,
                enqueued: enqueued,
                dropped: drops.count + unrecordedDrops,
                terminated: terminated
            )
            if let observer {
                for drop in drops {
                    observer.record(
                        .dropped(
                            eventID: drop.event,
                            subscriberID: drop.subscriber,
                            eventName: name
                        )
                    )
                }
                observer
                    .record(
                        .published(
                            eventID: envelope.id,
                            correlationID: envelope.correlationID,
                            eventName: name,
                            report: report
                        )
                    )
            }
            return .accepted(report)
        }

    }

    public func subscribe<E: Event>(
        to event: E.Type,
        bufferingPolicy: BufferingPolicy?
    ) -> EventSubscription<E> {
        let id = UUID()
        let topic = ObjectIdentifier(event)
        let name = E.eventName
        let (stream, continuation) = AsyncStream<EventEnvelope<E>>.makeStream(
            bufferingPolicy: (bufferingPolicy ?? configuration.defaultBufferingPolicy).resolveAsyncStream()
        )
        continuation.onTermination = { [weak self] _ in
            guard let self else { return }
            removeSubscriber(id, topic: topic)
        }
        let subscriber = Subscriber(
            id: id,
            eventName: name,
            yield: { value in
                // The topic key and this closure are both created from E.self.
                let envelope = value as! EventEnvelope<E>
                switch continuation.yield(envelope) {
                case .enqueued: return .enqueued
                case let .dropped(discarding): return .dropped(discarding.id)
                case .terminated: return .terminated
                @unknown default: return .terminated
                }
            },
            finish: {
                continuation.finish()
            }
        )

        let registered: Bool = state.withLock { state in
            guard !state.closed else { return false }
            state.topics[topic, default: [:]][id] = subscriber
            return true
        }

        if registered {
            observer?.record(.subscribed(subscriberID: id, eventName: name))
        } else {
            continuation.finish()
        }

        return EventSubscription(
            id: id,
            stream: stream,
            instrumentation: operationInstrumentation,
            cancellation: { [weak self] in
                continuation.finish()
                guard let self else { return }
                removeSubscriber(id, topic: topic)
            }
        )

    }

}

public extension EventBus {

    func shutdown() {
        guard let subscribers = close() else { return }
        subscribers.forEach { $0.finish() }
        if let observer {
            for subscriber in subscribers {
                observer.record(.unsubscribed(subscriberID: subscriber.id, eventName: subscriber.eventName))
            }
            observer.record(.shutdown)
        }
    }

}

private extension EventBus {

    private func close() -> [Subscriber]? {
        state.withLock { state in
            guard !state.closed else { return nil }
            state.closed = true
            let subscribers = state.topics.values.flatMap { $0.values }
            state.topics.removeAll()
            state.deduplicator = nil
            return subscribers
        }
    }

    func removeSubscriber(_ id: UUID, topic: ObjectIdentifier) {
        let removed = state.withLock { state in
            let removed = state.topics[topic]?.removeValue(forKey: id)
            if state.topics[topic]?.isEmpty == true {
                state.topics.removeValue(forKey: topic)
            }
            return removed
        }
        if let removed {
            observer?.record(
                .unsubscribed(
                    subscriberID: id,
                    eventName: removed.eventName
                )
            )
        }
    }

}
