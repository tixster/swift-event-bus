import DequeModule

#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

public typealias EventBusProtocol = EventPublisher & EventSubscriber

public final class EventBus: EventBusProtocol {

    private enum Delivery {
        case enqueued
        case dropped(UUID, evictedBuffered: Bool)
        case terminated
    }

    private struct Subscriber: Sendable {
        let id: UUID
        let eventName: String
        let correlationID: UUID?
        let yield: @Sendable (any Sendable) -> Delivery
        let finish: @Sendable () -> Void
    }

    private struct State: Sendable {
        var topics: [ObjectIdentifier: [UUID: Subscriber]] = [:]
        var replay: [ObjectIdentifier: Deque<any Sendable>] = [:]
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
        close()?.subscribers.forEach { $0.finish() }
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
        let replayCapacity = configuration.replayCapacity(for: E.self)
        let correlationID = envelope.correlationID
        let (publication, evicted): (Publication, (any Sendable)?) = state.withLock { state in
            guard !state.closed else { return (.closed, nil) }
            guard state.deduplicator?.insert(envelope.id) != false else {
                return (.duplicate, nil)
            }
            var evicted: (any Sendable)?
            if replayCapacity > 0 {
                state.replay[topic, default: []].append(envelope)
                if state.replay[topic, default: []].count > replayCapacity {
                    evicted = state.replay[topic]?.popFirst()
                }
            }
            let subscribers =
                state.topics[topic]?.values.filter {
                    $0.correlationID == nil || $0.correlationID == correlationID
                } ?? []
            return (.accepted(subscribers: subscribers), evicted)
        }
        // An evicted payload may run its own code when released.
        defer { withExtendedLifetime(evicted) {} }
        switch publication {
        case .closed:
            observer?.record(.rejected(eventID: envelope.id, eventName: name))
            return .closed
        case .duplicate:
            observer?.record(.duplicate(eventID: envelope.id, eventName: name))
            return .duplicate
        case let .accepted(subscribers):
            var enqueued: Int = .zero
            var droppedIncoming: Int = .zero
            var evictedBuffered: Int = .zero
            var drops: [(event: UUID, subscriber: UUID)] = []
            var terminated: Int = .zero
            subscribers.forEach { subscriber in
                switch subscriber.yield(envelope) {
                case .enqueued: enqueued += 1
                case let .dropped(id, evicted):
                    if evicted { evictedBuffered += 1 } else { droppedIncoming += 1 }
                    if observer != nil {
                        drops.append((id, subscriber.id))
                    }
                case .terminated: terminated += 1
                }
            }
            let report = DeliveryReport(
                subscribers: subscribers.count,
                enqueued: enqueued,
                overflow: .init(droppedIncoming: droppedIncoming, evictedBuffered: evictedBuffered),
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
        subscribe(to: event, replay: .zero, bufferingPolicy: bufferingPolicy)
    }

    /// Registers a subscription seeded with up to `count` recent accepted envelopes for this type.
    /// Replay also respects the subscription's buffer capacity and precedes live delivery.
    public func subscribe<E: Event>(
        to event: E.Type,
        replay count: Int,
        bufferingPolicy: BufferingPolicy? = nil
    ) -> EventSubscription<E> {
        register(to: event, correlationID: nil, replay: count, bufferingPolicy: bufferingPolicy)
    }

    /// Subscribes to live and replayed envelopes with the given correlation ID.
    /// Only matching envelopes enter the buffer. Register before publishing work for this correlation.
    @discardableResult
    public func subscribe<E: Event>(
        to event: E.Type,
        correlationID: UUID,
        replay count: Int = 0,
        bufferingPolicy: BufferingPolicy? = nil
    ) -> EventSubscription<E> {
        register(to: event, correlationID: correlationID, replay: count, bufferingPolicy: bufferingPolicy)
    }

    private func register<E: Event>(
        to event: E.Type,
        correlationID: UUID?,
        replay count: Int,
        bufferingPolicy: BufferingPolicy?
    ) -> EventSubscription<E> {
        precondition(count >= Int.zero, "Replay count must not be negative")
        let id = UUID()
        let topic = ObjectIdentifier(event)
        let name = E.eventName
        let policy = bufferingPolicy ?? configuration.defaultBufferingPolicy
        let replayCount = min(count, policy.capacity ?? count)
        let evictsBuffered = if case .bufferingNewest(let capacity) = policy { capacity > 0 } else { false }
        let (stream, continuation) = AsyncStream<EventEnvelope<E>>.makeStream(
            bufferingPolicy: policy.resolveAsyncStream()
        )
        continuation.onTermination = { [weak self] _ in
            guard let self else { return }
            removeSubscriber(id, topic: topic)
        }
        let subscriber = Subscriber(
            id: id,
            eventName: name,
            correlationID: correlationID,
            yield: { value in
                // The topic key and this closure are both created from E.self.
                let envelope = value as! EventEnvelope<E>
                switch continuation.yield(envelope) {
                case .enqueued: return .enqueued
                case let .dropped(discarding): return .dropped(discarding.id, evictedBuffered: evictsBuffered)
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
            // The stream is still private. Seed it before making it visible to publishers.
            if replayCount > 0, let history = state.replay[topic] {
                if let correlationID {
                    let matching = history.lazy.filter { ($0 as! EventEnvelope<E>).correlationID == correlationID }
                    for envelope in matching.suffix(replayCount) {
                        _ = subscriber.yield(envelope)
                    }
                } else {
                    for envelope in history.suffix(replayCount) {
                        _ = subscriber.yield(envelope)
                    }
                }
            }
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
        guard let (subscribers, replay) = close() else { return }
        defer { withExtendedLifetime(replay) {} }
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

    private func close() -> (subscribers: [Subscriber], replay: [ObjectIdentifier: Deque<any Sendable>])? {
        state.withLock { state in
            guard !state.closed else { return nil }
            state.closed = true
            let subscribers = state.topics.values.flatMap { $0.values }
            let history = state.replay
            state.topics.removeAll()
            state.replay.removeAll()
            state.deduplicator = nil
            return (subscribers, history)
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
