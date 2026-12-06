import Testing

@testable import EventBus

private struct Progress: Event {
    let value: Int
}

private struct Completed: Event {
    let value: Int
}

private struct Failed: Event {
    let reason: String
}

private struct BufferedSubscriber: EventSubscriber {
    let events: [any Event]

    func subscribe<E: Event>(to event: E.Type, bufferingPolicy: BufferingPolicy?) -> EventSubscription<E> {
        let (subscription, continuation) = EventSubscription<E>.makeStream(
            bufferingPolicy: bufferingPolicy ?? .unbounded
        )
        for case let payload as E in events {
            continuation.yield(EventEnvelope(payload: payload))
        }
        continuation.finish()
        return subscription
    }
}

private let noSubscribers = PublishResult.accepted(.init(subscribers: 0, enqueued: 0, dropped: 0, terminated: 0))

@available(macOS 13, iOS 16, tvOS 16, watchOS 9, *)
@Test(.timeLimit(.minutes(1)))
func correlatedWaitsOnOneBusIgnoreEventsForConcurrentOperations() async throws {
    let bus = EventBus(configuration: .init(defaultBufferingPolicy: .bufferingOldest(1)))
    let first = EventEnvelope(payload: Progress(value: 1))
    let second = EventEnvelope(payload: Progress(value: 2))
    let firstProgress = bus.subscribe(to: Progress.self, correlationID: first.correlationID)
    let firstCompletion = bus.subscribe(to: Completed.self, correlationID: first.correlationID)
    let secondProgress = bus.subscribe(to: Progress.self, correlationID: second.correlationID)
    let secondCompletion = bus.subscribe(to: Completed.self, correlationID: second.correlationID)

    #expect(bus.publish(Progress(value: 0)) == noSubscribers)
    #expect(bus.publish(Completed(value: 0)) == noSubscribers)
    async let publishFirst: Void = first.withContext {
        bus.publish(first)
        bus.publish(Completed(value: 1))
    }
    async let publishSecond: Void = second.withContext {
        bus.publish(second)
        bus.publish(Completed(value: 2))
    }
    _ = await (publishFirst, publishSecond)
    bus.shutdown()

    let (progress1, completion1) = try #require(await firstProgress.waitForAll(with: firstCompletion))
    let (progress2, completion2) = try #require(await secondProgress.waitForAll(with: secondCompletion))
    #expect(progress1.id == first.id)
    #expect(completion1.correlationID == first.correlationID)
    #expect(progress2.id == second.id)
    #expect(completion2.correlationID == second.correlationID)
}

@Test func correlatedReplayCountsOnlyMatchingEnvelopesAndPrecedesLiveDelivery() async {
    let bus = EventBus(configuration: .default.withReplayCapacity(4, for: Progress.self))
    let first = EventEnvelope(payload: Progress(value: 0))
    bus.publish(first)
    for value in 1...4 {
        if value.isMultiple(of: 2) {
            bus.publish(Progress(value: value))
        } else {
            bus.publish(EventEnvelope(correlationID: first.correlationID, payload: Progress(value: value)))
        }
    }

    let subscription = bus.subscribe(to: Progress.self, correlationID: first.correlationID, replay: 2)
    #expect(bus.publish(Progress(value: 5)) == noSubscribers)
    bus.publish(EventEnvelope(correlationID: first.correlationID, payload: Progress(value: 6)))
    bus.shutdown()

    let envelopes = await collect(subscription)
    #expect(envelopes.map(\.payload.value) == [1, 3, 6])
    #expect(envelopes.allSatisfy { $0.correlationID == first.correlationID })
}

@Test func nextReadsBufferedEnvelopeAndUnsubscribes() async throws {
    let bus = EventBus()
    let subscription = bus.subscribe(to: Progress.self)
    bus.publish(Progress(value: 7))

    #expect(try await subscription.next()?.payload.value == 7)
    #expect(bus.publish(Progress(value: 8)) == noSubscribers)
    bus.shutdown()
    #expect(try await bus.next(Progress.self) == nil)
}

@Test func oneShotCancellationUnsubscribesEvenWithABufferedEvent() async {
    let bus = EventBus()
    let subscription = bus.subscribe(to: Progress.self)
    bus.publish(Progress(value: 1))
    let waiter = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try await subscription.next()
    }

    await #expect(throws: CancellationError.self) { try await waiter.value }
    #expect(bus.publish(Progress(value: 2)) == noSubscribers)
}

@Test func observationLimitCountsHandlerCallsAndUnsubscribes() async {
    let bus = EventBus()
    let received = AdaptiveLock<[Int]>([])
    let empty = bus.observe(Progress.self, limit: 0) { _ in Issue.record("Zero limit ran a handler") }
    #expect(bus.publish(Progress(value: 0)) == noSubscribers)
    await empty.value

    let observer = bus.observe(Progress.self, limit: 2) { envelope in
        received.withLock { $0.append(envelope.payload.value) }
    }
    for value in 1...3 { bus.publish(Progress(value: value)) }
    await observer.value

    #expect(received.withLock { $0 } == [1, 2])
    #expect(bus.publish(Progress(value: 4)) == noSubscribers)
}

@available(macOS 13, iOS 16, tvOS 16, watchOS 9, *)
@Test func waitForAnyReturnsTheWinningEnvelopeAndCancelsBothSubscriptions() async throws {
    let bus = EventBus()
    let first = bus.subscribe(to: Progress.self)
    let second = bus.subscribe(to: Completed.self)
    let event = EventEnvelope(payload: Completed(value: 42))
    bus.publish(event)

    let (progress, completion) = try #require(await first.waitForAny(with: second, timeout: .seconds(2)))
    #expect(progress == nil)
    #expect(completion?.id == event.id)
    #expect(bus.publish(Progress(value: 1)) == noSubscribers)
    #expect(bus.publish(Completed(value: 2)) == noSubscribers)
}

@available(macOS 13, iOS 16, tvOS 16, watchOS 9, *)
@Test func waitForAnyDistinguishesSubscriptionsOfTheSameType() async throws {
    let bus = EventBus()
    let closed = bus.subscribe(to: Progress.self)
    closed.cancel()
    let completion = bus.subscribe(to: Completed.self)
    let active = bus.subscribe(to: Progress.self)
    let event = EventEnvelope(payload: Progress(value: 42))
    bus.publish(event)

    let (first, second, third) = try #require(await closed.waitForAny(with: completion, active, timeout: .seconds(2)))
    #expect(first == nil)
    #expect(second == nil)
    #expect(third?.id == event.id)
    #expect(bus.publish(Progress(value: 1)) == noSubscribers)
    #expect(bus.publish(Completed(value: 2)) == noSubscribers)
}

@available(macOS 13, iOS 16, tvOS 16, watchOS 9, *)
@Test func typeBasedWaitsAcceptThreeDifferentTypes() async throws {
    let winner = BufferedSubscriber(events: [Completed(value: 42)])
    let (progress, failure, completion) = try #require(
        await winner.waitForAny(Progress.self, Failed.self, Completed.self, timeout: .seconds(2))
    )
    #expect(progress == nil)
    #expect(failure == nil)
    #expect(completion?.payload.value == 42)

    let available = BufferedSubscriber(events: [Completed(value: 42), Progress(value: 7), Failed(reason: "test")])
    let (first, second, third) = try #require(
        await available.waitForAll(Progress.self, Failed.self, Completed.self, timeout: .seconds(2))
    )
    #expect(first.payload.value == 7)
    #expect(second.payload.reason == "test")
    #expect(third.payload.value == 42)
}

@available(macOS 13, iOS 16, tvOS 16, watchOS 9, *)
@Test func waitForAllReturnsEnvelopesInSubscriptionOrder() async throws {
    let bus = EventBus()
    let first = bus.subscribe(to: Progress.self)
    let second = bus.subscribe(to: Completed.self)
    bus.publish(Completed(value: 2))
    bus.publish(Progress(value: 1))
    let third = bus.subscribe(to: Progress.self)
    bus.publish(Progress(value: 3))
    let matches = try #require(await first.waitForAll(with: second, third, timeout: .seconds(2)))

    #expect(matches.0.payload.value == 1)
    #expect(matches.1.payload.value == 2)
    #expect(matches.2.payload.value == 3)
    bus.shutdown()
    #expect(try await bus.waitForAll(Progress.self, Completed.self) == nil)
    #expect(try await bus.waitForAny(Progress.self, Completed.self) == nil)
}

@available(macOS 13, iOS 16, tvOS 16, watchOS 9, *)
@Test func waitForAllEndsOtherSubscriptionsWhenOneFinishesEmpty() async throws {
    let bus = EventBus()
    let first = bus.subscribe(to: Progress.self)
    let second = bus.subscribe(to: Completed.self)
    let missing = bus.subscribe(to: Failed.self)
    missing.cancel()
    #expect(try await first.waitForAll(with: second, missing, timeout: .seconds(2)) == nil)
    #expect(bus.publish(Progress(value: 1)) == noSubscribers)
    #expect(bus.publish(Completed(value: 2)) == noSubscribers)
}

@available(macOS 13, iOS 16, tvOS 16, watchOS 9, *)
@Test func emptyWaitsFinishWithoutWaitingForTheTimeout() async throws {
    let bus = EventBus()
    let firstMatch: Void? = try await bus.waitForAny(timeout: .zero)
    let allMatches: Void? = try await bus.waitForAll(timeout: .zero)
    #expect(firstMatch == nil)
    #expect(allMatches != nil)
}

@available(macOS 13, iOS 16, tvOS 16, watchOS 9, *)
@Test func bothWaitsRemoveSubscriptionsOnTimeoutOrCancellation() async {
    let bus = EventBus()
    await #expect(throws: EventWaitError.timedOut) {
        try await bus.waitForAll(Progress.self, Completed.self, timeout: .milliseconds(10))
    }
    #expect(bus.publish(Progress(value: 1)) == noSubscribers)
    #expect(bus.publish(Completed(value: 1)) == noSubscribers)
    await #expect(throws: EventWaitError.timedOut) {
        try await bus.waitForAny(Progress.self, Completed.self, Failed.self, timeout: .milliseconds(10))
    }
    #expect(bus.publish(Progress(value: 1)) == noSubscribers)
    #expect(bus.publish(Completed(value: 1)) == noSubscribers)
    #expect(bus.publish(Failed(reason: "test")) == noSubscribers)

    let first = bus.subscribe(to: Progress.self)
    let second = bus.subscribe(to: Completed.self)
    let waiter = Task { try await first.waitForAny(with: second) }
    waiter.cancel()
    await #expect(throws: CancellationError.self) { try await waiter.value }
    #expect(bus.publish(Progress(value: 2)) == noSubscribers)
    #expect(bus.publish(Completed(value: 2)) == noSubscribers)
}

@Test func replayUsesAcceptedEnvelopesAndRespectsTheSubscriptionCapacity() async throws {
    let bus = EventBus(configuration: .init(deduplication: .lastEvents(10), replayCapacityPerType: 2))
    let retained = EventEnvelope(metadata: ["phase": "download"], payload: Progress(value: 2))
    bus.publish(Progress(value: 1))
    bus.publish(retained)
    bus.publish(Completed(value: 100))
    bus.publish(Progress(value: 3))
    #expect(bus.publish(retained) == .duplicate)

    let replay = bus.subscribe(to: Progress.self, replay: 3, bufferingPolicy: .unbounded)
    let bounded = bus.subscribe(to: Progress.self, replay: 3, bufferingPolicy: .bufferingOldest(1))
    let live = bus.subscribe(to: Progress.self)
    bus.publish(Progress(value: 4))
    bus.shutdown()

    let envelopes = await collect(replay)
    #expect(envelopes.map(\.payload.value) == [2, 3, 4])
    let first = try #require(envelopes.first)
    #expect(first.id == retained.id)
    #expect(first.metadata == retained.metadata)
    #expect(await collect(bounded).map(\.payload.value) == [3])
    #expect(await collect(live).map(\.payload.value) == [4])
    #expect(await collect(bus.subscribe(to: Progress.self, replay: 3)).isEmpty)
}

@Test func replayAndConcurrentRegistrationDeliverASequentialPublicationExactlyOnce() async {
    for _ in 0..<20 {
        let bus = EventBus(configuration: .init(replayCapacityPerType: 64))
        async let subscription = bus.subscribe(to: Progress.self, replay: 64, bufferingPolicy: .unbounded)
        for value in 0..<64 { bus.publish(Progress(value: value)) }
        let replay = await subscription
        bus.shutdown()
        let values = await collect(replay).map(\.payload.value)
        #expect(values == Array(0..<64))
    }
}

@Test func replaySupportsStandardAsyncSequenceFilterAndMap() async {
    let bus = EventBus(configuration: .init(replayCapacityPerType: 3))
    for value in 1...3 { bus.publish(Progress(value: value)) }
    let subscription = bus.subscribe(to: Progress.self, replay: 3)
    bus.shutdown()
    let evenValues = subscription.filter { $0.payload.value.isMultiple(of: 2) }.map(\.payload.value)
    let values = await evenValues.reduce(into: [Int]()) { $0.append($1) }
    #expect(values == [2])
}

@available(macOS 13, iOS 16, tvOS 16, watchOS 9, *)
@Test func debounceEmitsAfterSilenceAndFlushesLastEnvelopeOnFinish() async {
    let (source, input) = EventSubscription<Progress>.makeStream()
    let debounced = source.debounce(for: .milliseconds(25))
    let first = EventEnvelope(payload: Progress(value: 1))
    input.yield(first)

    var iterator = debounced.makeAsyncIterator()
    #expect(await iterator.next()?.id == first.id)
    input.yield(EventEnvelope(payload: Progress(value: 2)))
    input.yield(EventEnvelope(payload: Progress(value: 3)))
    input.finish()
    #expect(await iterator.next()?.payload.value == 3)
    #expect(await iterator.next() == nil)
}

@available(macOS 13, iOS 16, tvOS 16, watchOS 9, *)
@Test(arguments: [true, false])
func throttleEmitsFirstAndOptionallyLatest(latest: Bool) async {
    let (source, input) = EventSubscription<Progress>.makeStream()
    for value in 1...3 { input.yield(EventEnvelope(payload: Progress(value: value))) }
    input.finish()
    let throttled = source.throttle(for: .milliseconds(200), latest: latest)
    let values = await throttled.reduce(into: [Int]()) { $0.append($1.payload.value) }
    #expect(values == (latest ? [1, 3] : [1]))
}

@available(macOS 13, iOS 16, tvOS 16, watchOS 9, *)
@Test func cancellingTimedConsumerCancelsTheSourceSubscription() async {
    let bus = EventBus()
    let source = bus.subscribe(to: Progress.self)
    let debounced = source.debounce(for: .seconds(60))
    let consumer = Task { for await _ in debounced {} }
    consumer.cancel()
    await consumer.value

    #expect(bus.publish(Progress(value: 0)) == noSubscribers)
}

private func collect<E: Event>(_ sequence: EventSubscription<E>) async -> [EventEnvelope<E>] {
    var elements: [EventEnvelope<E>] = []
    for await element in sequence { elements.append(element) }
    return elements
}
