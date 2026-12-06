import Testing

@testable import EventBus

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

private struct Changed: Event {
    static let eventName = "changed"
    let value: Int
}

private struct Other: Event {
    static let eventName = Changed.eventName
}

private enum SourceKey: EventContextKey {
    typealias Value = String
}

private final class Recorder: EventBusObserver {
    private let observations = AdaptiveLock<[EventBusObservation]>([])
    var recorded: [EventBusObservation] { observations.withLock { $0 } }

    func record(_ observation: EventBusObservation) {
        observations.withLock { $0.append(observation) }
    }
}

private struct TestLogger: EventLogger {
    let messages = AdaptiveLock<[String]>([])

    func log(level: LogLevel, message: String, metadata: [String: String]) {
        messages.withLock { $0.append(message) }
    }
}

@Test func configuredLoggingWorksAlongsideACustomObserver() {
    let recorder = Recorder()
    let logger = TestLogger()
    let bus = EventBus(observer: recorder, instrumentation: [.logging(logger)])

    #expect(bus.publish(Changed(value: 1)).isAccepted)
    bus.shutdown()

    #expect(logger.messages.withLock { $0 } == ["event.published", "eventbus.shutdown"])
    let observations = recorder.recorded
    #expect(observations.count == 2)
    #expect(observations.contains { if case .published = $0 { true } else { false } })
    #expect(observations.contains { if case .shutdown = $0 { true } else { false } })
}

@Test func configuredObserversRunInOrderAlongsideTheInitializerObserver() {
    struct OrderedObserver: EventBusObserver {
        let name: String
        let calls: AdaptiveLock<[String]>

        func record(_ observation: EventBusObservation) {
            calls.withLock { $0.append(name) }
        }
    }

    let calls = AdaptiveLock<[String]>([])
    let bus = EventBus(
        observer: OrderedObserver(name: "initializer", calls: calls),
        instrumentation: [
            .observer(OrderedObserver(name: "delivery", calls: calls)),
            .observer(OrderedObserver(name: "audit", calls: calls)),
        ]
    )

    #expect(bus.publish(Changed(value: 1)).isAccepted)
    bus.shutdown()
    #expect(calls.withLock { $0 } == ["initializer", "delivery", "audit", "initializer", "delivery", "audit"])
}

private func collect<E: Event>(_ subscription: EventSubscription<E>) async -> [EventEnvelope<E>] {
    var values: [EventEnvelope<E>] = []
    for await envelope in subscription {
        values.append(envelope)
    }
    return values
}

@Test func broadcastsByTypeEvenWhenNamesMatch() async {
    let bus = EventBus()
    let first = bus.subscribe(to: Changed.self)
    let second = bus.subscribe(to: Changed.self)
    let other = bus.subscribe(to: Other.self)
    let result = bus.publish(Changed(value: 42), metadata: ["source": "test"])
    bus.shutdown()

    #expect(result == .accepted(.init(subscribers: 2, enqueued: 2, dropped: 0, terminated: 0)))
    let firstValues = await collect(first)
    let secondValues = await collect(second)
    #expect(firstValues.map(\.payload.value) == [42])
    #expect(secondValues.map(\.id) == firstValues.map(\.id))
    #expect(firstValues.first?.metadata == ["source": "test"])
    #expect(await collect(other).isEmpty)
}

@Test(arguments: [BufferingPolicy.bufferingNewest(1), .bufferingOldest(1)])
func overflowReportsTheDiscardedEnvelope(policy: BufferingPolicy) async {
    let recorder = Recorder()
    let bus = EventBus(observer: recorder)
    let subscription = bus.subscribe(to: Changed.self, bufferingPolicy: policy)
    let first = EventEnvelope(payload: Changed(value: 1))
    let second = EventEnvelope(payload: Changed(value: 2))
    bus.publish(first)
    let result = bus.publish(second)
    bus.shutdown()

    #expect(result == .accepted(.init(subscribers: 1, enqueued: 0, dropped: 1, terminated: 0)))
    let keepsNewest = policy == .bufferingNewest(1)
    guard case let .accepted(report) = result else {
        Issue.record("Expected an accepted publication")
        return
    }
    #expect(report.overflow == .init(droppedIncoming: keepsNewest ? 0 : 1, evictedBuffered: keepsNewest ? 1 : 0))
    #expect(await collect(subscription).map(\.id) == [keepsNewest ? second.id : first.id])
    let drops = recorder.recorded.compactMap { observation -> UUID? in
        if case let .dropped(id, subscriberID, _) = observation {
            #expect(subscriberID == subscription.id)
            return id
        }
        return nil
    }
    #expect(drops == [keepsNewest ? first.id : second.id])
}

@Test(arguments: [BufferingPolicy.bufferingNewest(0), .bufferingOldest(0)])
func zeroCapacityDropsWhenNoConsumerIsWaiting(policy: BufferingPolicy) async {
    let bus = EventBus()
    let subscription = bus.subscribe(to: Changed.self, bufferingPolicy: policy)
    let result = bus.publish(Changed(value: 1))
    bus.shutdown()
    #expect(result == .accepted(.init(subscribers: 1, enqueued: 0, dropped: 1, terminated: 0)))
    guard case let .accepted(report) = result else {
        Issue.record("Expected an accepted publication")
        return
    }
    #expect(report.overflow == .init(droppedIncoming: 1, evictedBuffered: 0))
    #expect(await collect(subscription).isEmpty)
}

@Test func reportCountsBothOverflowOutcomesForTheSamePublication() async {
    let bus = EventBus()
    let newest = bus.subscribe(to: Changed.self, bufferingPolicy: .bufferingNewest(1))
    let oldest = bus.subscribe(to: Changed.self, bufferingPolicy: .bufferingOldest(1))
    let unbounded = bus.subscribe(to: Changed.self, bufferingPolicy: .unbounded)
    bus.publish(Changed(value: 1))
    let result = bus.publish(Changed(value: 2))
    bus.shutdown()

    #expect(result == .accepted(.init(subscribers: 3, enqueued: 1, dropped: 2, terminated: 0)))
    guard case let .accepted(report) = result else {
        Issue.record("Expected an accepted publication")
        return
    }
    #expect(report.overflow == .init(droppedIncoming: 1, evictedBuffered: 1))
    #expect(await collect(newest).map(\.payload.value) == [2])
    #expect(await collect(oldest).map(\.payload.value) == [1])
    #expect(await collect(unbounded).map(\.payload.value) == [1, 2])
}

@Test func replayCapacityOverridesUseConcreteTypesAndPreserveTheDefault() async {
    struct DefaultCapacity: Event { let value: Int }

    let defaults = EventBusConfiguration(replayCapacityPerType: 2)
    let configuration = defaults.withReplayCapacity(1, for: Changed.self).withReplayCapacity(0, for: Other.self)
    #expect(defaults.replayCapacity(for: Changed.self) == 2)
    #expect(configuration.replayCapacity(for: Changed.self) == 1)
    #expect(configuration.replayCapacity(for: Other.self) == 0)
    #expect(configuration.replayCapacity(for: DefaultCapacity.self) == 2)
    let bus = EventBus(configuration: configuration)
    for value in 1...3 {
        bus.publish(Changed(value: value))
        bus.publish(Other())
        bus.publish(DefaultCapacity(value: value))
    }

    let changed = bus.subscribe(to: Changed.self, replay: 3)
    let disabled = bus.subscribe(to: Other.self, replay: 3)
    let fallback = bus.subscribe(to: DefaultCapacity.self, replay: 3)
    bus.shutdown()
    #expect(await collect(changed).map(\.payload.value) == [3])
    #expect(await collect(disabled).isEmpty)
    #expect(await collect(fallback).map(\.payload.value) == [2, 3])
}

@Test func cancellationAndShutdownAreIdempotent() async {
    let recorder = Recorder()
    let bus = EventBus(observer: recorder)
    let subscription = bus.subscribe(to: Changed.self)
    subscription.cancel()
    subscription.cancel()
    #expect(await collect(subscription).isEmpty)
    #expect(
        bus.publish(Changed(value: 1))
            == .accepted(
                .init(subscribers: 0, enqueued: 0, dropped: 0, terminated: 0)
            )
    )
    let active = bus.subscribe(to: Changed.self)
    bus.shutdown()
    bus.shutdown()
    #expect(await collect(active).isEmpty)
    #expect(bus.publish(Changed(value: 2)) == .closed)
    #expect(await collect(bus.subscribe(to: Other.self)).isEmpty)
    let unsubscribed = recorder.recorded.compactMap { observation -> UUID? in
        if case let .unsubscribed(id, _) = observation { return id }
        return nil
    }
    #expect(unsubscribed == [subscription.id, active.id])
    #expect(recorder.recorded.filter { if case .shutdown = $0 { true } else { false } }.count == 1)
}

@Test func consumerTaskCancellationRemovesSubscription() async {
    let bus = EventBus()
    let subscription = bus.subscribe(to: Changed.self)
    let consumer = Task { await collect(subscription) }
    consumer.cancel()
    #expect(await consumer.value.isEmpty)
    #expect(
        bus.publish(Changed(value: 1))
            == .accepted(
                .init(subscribers: 0, enqueued: 0, dropped: 0, terminated: 0)
            )
    )
}

@Test func releasingSubscriptionRemovesItAndReleasingBusFinishesStreams() async throws {
    var bus: EventBus? = EventBus()
    do {
        let subscription = try #require(bus).subscribe(to: Changed.self)
        withExtendedLifetime(subscription) {}
    }
    #expect(
        bus?.publish(Changed(value: 1))
            == .accepted(
                .init(subscribers: 0, enqueued: 0, dropped: 0, terminated: 0)
            )
    )
    let retained = try #require(bus).subscribe(to: Changed.self)
    bus = nil
    #expect(await collect(retained).isEmpty)
}

@Test func deduplicationIsBusWideBoundedFIFO() {
    let bus = EventBus(deduplication: .lastEvents(2))
    let first = EventEnvelope(payload: Changed(value: 1))
    #expect(bus.publish(first).isAccepted)
    #expect(bus.publish(Changed(value: 2)).isAccepted)
    #expect(bus.publish(EventEnvelope(id: first.id, payload: Other())) == .duplicate)
    #expect(bus.publish(Changed(value: 3)).isAccepted)
    #expect(bus.publish(first).isAccepted)

    let defaultBus = EventBus()
    #expect(defaultBus.publish(first).isAccepted)
    #expect(defaultBus.publish(first).isAccepted)
}

@Test func contextPropagatesAcrossAnObserverTask() async throws {
    let bus = EventBus()
    let output = bus.subscribe(to: Other.self)
    var context = EventContextValues()
    context[SourceKey.self] = "import"
    let parent = EventEnvelope(context: context, payload: Changed(value: 1))
    let observer = bus.observe(Changed.self, bufferingPolicy: .bufferingNewest(1)) { _ in
        await Task.yield()
        bus.publish(Other())
        bus.shutdown()
    }
    bus.publish(parent)
    let child = try #require(await collect(output).first)
    await observer.value

    #expect(child.causationID == parent.id)
    #expect(child.correlationID == parent.correlationID)
    #expect(child.context[SourceKey.self] == "import")
    #expect(EventContext.currentEventID == nil)
}

@Test func concurrentPublishAndDedupReachBothSubscribersExactlyOnce() async {
    let bus = EventBus(deduplication: .lastEvents(256))
    let first = bus.subscribe(to: Changed.self, bufferingPolicy: .unbounded)
    let second = bus.subscribe(to: Changed.self, bufferingPolicy: .unbounded)
    let envelopes = (0..<200).map { EventEnvelope(payload: Changed(value: $0)) }
    await withTaskGroup(of: Void.self) { group in
        for envelope in envelopes + envelopes {
            group.addTask { bus.publish(envelope) }
        }
    }
    bus.shutdown()
    let firstValues = await collect(first)
    let secondValues = await collect(second)
    let expected = Set(envelopes.map(\.id))
    #expect(firstValues.count == expected.count)
    #expect(secondValues.count == expected.count)
    #expect(Set(firstValues.map(\.id)) == expected)
    #expect(Set(secondValues.map(\.id)) == expected)
}

private enum SubscriptionEnd: CaseIterable, Sendable {
    case cancel
    case shutdown
}

private actor RaceStart {
    private var waiting: CheckedContinuation<Void, Never>?

    func meet() async {
        if let waiting {
            self.waiting = nil
            waiting.resume()
        } else {
            await withCheckedContinuation { waiting = $0 }
        }
    }
}

@Test(.timeLimit(.minutes(1)), arguments: SubscriptionEnd.allCases)
private func publicationRacingSubscriptionEndReportsActualDelivery(end: SubscriptionEnd) async {
    for iteration in 0..<100 {
        let recorder = Recorder()
        let bus = EventBus(observer: recorder)
        let subscription = bus.subscribe(to: Changed.self)
        let envelope = EventEnvelope(payload: Changed(value: iteration))
        let start = RaceStart()

        async let publication = {
            await start.meet()
            return bus.publish(envelope)
        }()
        await start.meet()
        switch end {
        case .cancel: subscription.cancel()
        case .shutdown: bus.shutdown()
        }
        let result = await publication
        let receivedIDs = await collect(subscription).map(\.id)

        switch result {
        case .accepted(let report):
            #expect(report.subscribers <= 1)
            #expect(report.dropped == 0)
            #expect(report.subscribers == report.enqueued + report.terminated)
            #expect(receivedIDs == (report.enqueued == 1 ? [envelope.id] : []))
        case .closed:
            #expect(end == .shutdown)
            #expect(receivedIDs.isEmpty)
        case .duplicate:
            Issue.record("A publication without deduplication was marked as a duplicate")
        }

        bus.shutdown()
        let unsubscribed = recorder.recorded.compactMap { observation -> UUID? in
            if case let .unsubscribed(id, _) = observation { return id }
            return nil
        }
        #expect(unsubscribed == [subscription.id])
    }
}

@Test(.timeLimit(.minutes(1)))
func observationInheritsBusBufferingPolicy() async {
    let bus = EventBus(configuration: .init(defaultBufferingPolicy: .bufferingNewest(1)))
    let (handlerStarted, start) = AsyncStream<Void>.makeStream()
    let (handlerMayReturn, resume) = AsyncStream<Void>.makeStream()
    let received = AdaptiveLock<[Int]>([])
    let consumer = bus.observe(Changed.self) { envelope in
        if envelope.payload.value == 0 {
            start.finish()
            for await _ in handlerMayReturn {}
        }
        received.withLock { $0.append(envelope.payload.value) }
    }
    defer {
        resume.finish()
        consumer.cancel()
        bus.shutdown()
    }

    #expect(bus.publish(Changed(value: 0)).isAccepted)
    for await _ in handlerStarted {}
    #expect(bus.publish(Changed(value: 1)).isAccepted)
    #expect(bus.publish(Changed(value: 2)) == .accepted(.init(subscribers: 1, enqueued: 0, dropped: 1, terminated: 0)))
    bus.shutdown()
    resume.finish()
    await consumer.value
    #expect(received.withLock { $0 } == [0, 2])
}

private struct CallbackObserver: EventBusObserver {
    let callback: @Sendable (EventBusObservation) -> Void

    func record(_ observation: EventBusObservation) {
        callback(observation)
    }
}

@Test(.timeLimit(.minutes(1)))
func callerTaskCancellationEndsConsumption() async {
    let (subscribed, signalSubscription) = AsyncStream<Void>.makeStream()
    let bus = EventBus(
        observer: CallbackObserver { observation in
            if case .subscribed = observation {
                signalSubscription.finish()
            }
        }
    )
    let consumer = Task {
        await bus.consume(Changed.self) { _ in
            Issue.record("Unexpected event")
        }
    }
    defer {
        consumer.cancel()
        bus.shutdown()
    }

    for await _ in subscribed {}
    consumer.cancel()
    await consumer.value
    #expect(bus.publish(Changed(value: 1)) == .accepted(.init(subscribers: 0, enqueued: 0, dropped: 0, terminated: 0)))
}

@Test func observerCanReenterBus() async {
    let reference = AdaptiveLock<EventBus?>(nil)
    let bus = EventBus(
        observer: CallbackObserver { observation in
            if case .published = observation {
                reference.withLock { $0 }?.shutdown()
            }
        }
    )
    reference.withLock { $0 = bus }
    defer { reference.withLock { $0 = nil } }
    let subscription = bus.subscribe(to: Changed.self)
    #expect(bus.publish(Changed(value: 7)).isAccepted)
    #expect(await collect(subscription).map(\.payload.value) == [7])
    #expect(bus.publish(Changed(value: 8)) == .closed)
}

@Test func iteratorKeepsTemporarySubscriptionAlive() async {
    let bus = EventBus()
    var iterator = bus.subscribe(to: Changed.self).makeAsyncIterator()
    #expect(
        bus.publish(Changed(value: 42))
            == .accepted(
                .init(subscribers: 1, enqueued: 1, dropped: 0, terminated: 0)
            )
    )
    bus.shutdown()

    #expect(await iterator.next()?.payload.value == 42)
    #expect(await iterator.next() == nil)
}
