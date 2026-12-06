import Testing

@testable import EventBus

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

private struct ClockEvent: Event {
    let value: Int
}

private let noSubscribers = PublishResult.accepted(.init(subscribers: 0, enqueued: 0, dropped: 0, terminated: 0))

@available(macOS 13, iOS 16, tvOS 16, watchOS 9, *)
private final class ManualClock: Clock {
    typealias Instant = ContinuousClock.Instant

    private struct Sleep: Sendable {
        let deadline: Instant
        let continuation: AsyncStream<Void>.Continuation
    }

    private struct State: Sendable {
        var now = ContinuousClock().now
        var sleeping: [UUID: Sleep] = [:]
    }

    let deadlines: AsyncStream<Instant>
    private let registered: AsyncStream<Instant>.Continuation
    private let state = AdaptiveLock(State())

    init() {
        (deadlines, registered) = AsyncStream.makeStream()
    }

    var now: Instant { state.withLock { $0.now } }
    var minimumResolution: Duration { .nanoseconds(1) }
    var pendingSleeps: Int { state.withLock { $0.sleeping.count } }

    func sleep(until deadline: Instant, tolerance: Duration?) async throws {
        try Task.checkCancellation()
        let id = UUID()
        let (wake, continuation) = AsyncStream<Void>.makeStream()
        let pending = state.withLock { state in
            guard deadline > state.now else { return false }
            state.sleeping[id] = Sleep(deadline: deadline, continuation: continuation)
            return true
        }
        guard pending else { return }
        defer { _ = state.withLock { $0.sleeping.removeValue(forKey: id) } }
        registered.yield(deadline)
        for await _ in wake {}
        try Task.checkCancellation()
    }

    func advance(by duration: Duration) {
        let due = state.withLock { state in
            state.now = state.now.advanced(by: duration)
            let due = state.sleeping.filter { $0.value.deadline <= state.now }
            for id in due.keys {
                state.sleeping.removeValue(forKey: id)
            }
            return due.values.map(\.continuation)
        }
        for continuation in due {
            continuation.finish()
        }
    }
}

@available(macOS 13, iOS 16, tvOS 16, watchOS 9, *)
@Test(.timeLimit(.minutes(1)))
func debounceEmitsAtTheSuppliedClockDeadline() async {
    let clock = ManualClock()
    let start = clock.now
    let (source, input) = EventSubscription<ClockEvent>.makeStream()
    let debounced = source.debounce(for: .seconds(1), clock: clock)
    defer { input.finish() }
    input.yield(EventEnvelope(payload: ClockEvent(value: 1)))

    var deadlines = clock.deadlines.makeAsyncIterator()
    #expect(await deadlines.next() == start.advanced(by: .seconds(1)))
    clock.advance(by: .milliseconds(999))
    #expect(clock.pendingSleeps == 1)
    clock.advance(by: .milliseconds(1))

    var iterator = debounced.makeAsyncIterator()
    #expect(await iterator.next()?.payload.value == 1)
    input.finish()
    #expect(await iterator.next() == nil)
}

@available(macOS 13, iOS 16, tvOS 16, watchOS 9, *)
@Test(.timeLimit(.minutes(1)))
func throttleUsesTheSuppliedClockForItsTrailingEmission() async {
    let clock = ManualClock()
    let start = clock.now
    let (source, input) = EventSubscription<ClockEvent>.makeStream()
    let throttled = source.throttle(for: .seconds(1), clock: clock)
    defer { input.finish() }
    input.yield(EventEnvelope(payload: ClockEvent(value: 1)))
    var iterator = throttled.makeAsyncIterator()
    #expect(await iterator.next()?.payload.value == 1)
    input.yield(EventEnvelope(payload: ClockEvent(value: 2)))

    var deadlines = clock.deadlines.makeAsyncIterator()
    #expect(await deadlines.next() == start.advanced(by: .seconds(1)))
    clock.advance(by: .seconds(1))
    #expect(await iterator.next()?.payload.value == 2)
    input.finish()
    #expect(await iterator.next() == nil)
}

@available(macOS 13, iOS 16, tvOS 16, watchOS 9, *)
@Test(.timeLimit(.minutes(1)))
func waitTimesOutAtTheSuppliedClockDeadline() async {
    let clock = ManualClock()
    let start = clock.now
    let bus = EventBus()
    async let wait: Void = {
        await #expect(throws: EventWaitError.timedOut) {
            try await bus.waitForAll(ClockEvent.self, timeout: .seconds(1), clock: clock)
        }
    }()

    var deadlines = clock.deadlines.makeAsyncIterator()
    #expect(await deadlines.next() == start.advanced(by: .seconds(1)))
    clock.advance(by: .milliseconds(999))
    #expect(clock.pendingSleeps == 1)
    clock.advance(by: .milliseconds(1))

    await wait
    #expect(bus.publish(ClockEvent(value: 1)) == noSubscribers)
}

@available(macOS 13, iOS 16, tvOS 16, watchOS 9, *)
@Test(.timeLimit(.minutes(1)))
func cancellingAWaitCancelsItsPendingClockSleep() async {
    let clock = ManualClock()
    let bus = EventBus()
    let subscription = bus.subscribe(to: ClockEvent.self)
    let waiter = Task { try await subscription.waitForAny(timeout: .seconds(1), clock: clock) }
    defer { waiter.cancel() }
    var deadlines = clock.deadlines.makeAsyncIterator()
    #expect(await deadlines.next() != nil)

    waiter.cancel()
    await #expect(throws: CancellationError.self) { try await waiter.value }
    #expect(clock.pendingSleeps == 0)
    #expect(bus.publish(ClockEvent(value: 1)) == noSubscribers)
}
