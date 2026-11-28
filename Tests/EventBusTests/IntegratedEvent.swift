import EventBus
import Testing

private struct IntegratedEvent: Event {
    let value: Int
}

@MainActor
@Test func handleReturnsAValueAndKeepsTheSubscriptionAfterAnError() async {
    enum HandlerError: Error { case retryNextEvent }

    let bus = EventBus()
    let subscription = bus.subscribe(to: IntegratedEvent.self)
    defer {
        subscription.cancel()
        bus.shutdown()
    }

    bus.publish(IntegratedEvent(value: 1))
    var result: Int?
    for await envelope in subscription {
        do {
            result = try await subscription.handle(envelope) { event in
                await Task.yield()
                #expect(EventContext.currentEventID == event.id)
                #expect(EventContext.correlationID == event.correlationID)
                if event.payload.value == 1 { throw HandlerError.retryNextEvent }
                return event.payload.value
            }
            break
        } catch HandlerError.retryNextEvent {
            #expect(EventContext.currentEventID == nil)
            let next = bus.publish(IntegratedEvent(value: 2))
            #expect(next == .accepted(.init(subscribers: 1, enqueued: 1, dropped: 0, terminated: 0)))
            bus.shutdown()
        } catch {
            Issue.record(error)
            break
        }
    }
    #expect(result == 2)
    #expect(EventContext.currentEventID == nil)
}

private struct StubSubscriber: EventSubscriber {
    let events: [any Event]
    let onTermination: @Sendable () -> Void

    func subscribe<E: Event>(to event: E.Type, bufferingPolicy: BufferingPolicy?) -> EventSubscription<E> {
        let (subscription, continuation) = EventSubscription<E>.makeStream(
            bufferingPolicy: bufferingPolicy ?? .unbounded
        )
        continuation.onTermination = { _ in onTermination() }
        for payload in events.compactMap({ $0 as? E }) {
            continuation.yield(EventEnvelope(payload: payload))
        }
        return subscription
    }
}

@MainActor
@Test func consumeRestoresContextAndFinishesCustomSubscriptionOnError() async {
    enum HandlerError: Error, Equatable { case stop }

    await confirmation("Subscription finishes") { finished in
        let subscriber = StubSubscriber(
            events: [IntegratedEvent(value: 1), IntegratedEvent(value: 2)],
            onTermination: { finished() }
        )
        var values: [Int] = []
        await #expect(throws: HandlerError.stop) {
            try await subscriber.consume(IntegratedEvent.self) { envelope in
                #expect(EventContext.currentEventID == envelope.id)
                #expect(EventContext.correlationID == envelope.correlationID)
                values.append(envelope.payload.value)
                throw HandlerError.stop
            }
        }
        #expect(values == [1])
        #expect(EventContext.currentEventID == nil)
    }
}

#if Dependencies
    import Dependencies

    @Test func dependencyOverrideSharesAnInstanceAcrossFacades() async throws {
        let bus = EventBus()
        try await withDependencies {
            $0.eventBus = bus
        } operation: {
            @Dependency(\.eventSubscriber) var subscriber
            @Dependency(\.eventPublisher) var publisher
            let subscription = subscriber.subscribe(to: IntegratedEvent.self)
            #expect(publisher.publish(IntegratedEvent(value: 42)).isAccepted)
            bus.shutdown()

            var iterator = subscription.makeAsyncIterator()
            let value = try #require(await iterator.next())
            #expect(value.payload.value == 42)
            #expect(await iterator.next() == nil)
        }
    }
#endif

#if Tracing
    import Tracing

    private enum TraceMarker: InstrumentationContextKey {
        typealias Value = String
    }

    @Test func tracingPassesContextAcrossBroadcastAndConsumer() async throws {
        let bus = EventBus()
        let publisher = TracingEventPublisher(publisher: bus)
        let input = bus.subscribe(to: IntegratedEvent.self)
        var trace = InstrumentationContext.topLevel
        trace[TraceMarker.self] = "request"
        let envelope = EventEnvelope(payload: IntegratedEvent(value: 42))

        InstrumentationContext.$current.withValue(trace) {
            #expect(publisher.publish(envelope).isAccepted)
        }
        bus.shutdown()

        var iterator = input.makeAsyncIterator()
        let received = try #require(await iterator.next())
        #expect(received.id == envelope.id)
        #expect(received.timestamp == envelope.timestamp)
        #expect(received.context.serviceContext?[TraceMarker.self] == "request")
        let value = await TracingEventHandler().handle(received, name: "event.consume") { event in
            #expect(InstrumentationContext.current?[TraceMarker.self] == "request")
            #expect(EventContext.values.serviceContext?[TraceMarker.self] == "request")
            #expect(EventContext.currentEventID == received.id)
            return event.value
        }
        #expect(value == 42)
        #expect(InstrumentationContext.current == nil)
    }
#endif
