//
//  SDKEvent.swift
//  swift-event-bus
//
//  Created by Кирилл Тила on 28.11.2026.
//

#if OpenTelemetrySDK
    import EventBus
    import InMemoryExporter
    import OpenTelemetryApi
    import OpenTelemetrySdk
    import OTelSwiftTracing
    import Testing
    import Tracing

    private struct SDKEvent: Event {}

    private struct SubscriptionObserver: EventBusObserver {
        let ready: AsyncStream<Void>.Continuation

        func record(_ observation: EventBusObservation) {
            if case .subscribed = observation { ready.finish() }
        }
    }

    @Test(arguments: [false, true])
    func officialSDKBridgeTracesPublicationAndConsumption(useTaskContext: Bool) async throws {
        let exporter = InMemoryExporter()
        let provider = TracerProviderBuilder()
            .add(spanProcessor: SimpleSpanProcessor(spanExporter: exporter))
            .build()
        #if canImport(Darwin) && canImport(os)
            OpenTelemetrySDKBackend.addSignposts(to: provider)
        #endif
        let tracer = OTelTracer(
            tracerProvider: provider,
            propagator: W3CTraceContextPropagator(),
            instrumentationName: "swift-event-bus"
        )
        let propagation = OpenTelemetryPropagation(instrument: tracer)
        let incoming = "00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01"
        let context = propagation.extract(from: ["Traceparent": incoming])
        let taskContext = try #require(
            propagation.extract(from: ["traceparent": "00-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa-bbbbbbbbbbbbbbbb-01"])
                .serviceContext
        )
        let publishContext = useTaskContext ? taskContext : nil
        let expectedParent = try #require((publishContext ?? context.serviceContext)?.otelSpanContext)

        let bus = EventBus()
        let subscription = bus.subscribe(to: SDKEvent.self)
        let publisher = TracingEventPublisher(publisher: bus)
        let envelope = EventEnvelope(context: context, payload: SDKEvent())
        let result = withTracer(tracer) {
            InstrumentationContext.$current.withValue(publishContext) {
                publisher.publish(envelope)
            }
        }
        bus.shutdown()
        #expect(result.isAccepted)

        var iterator = subscription.makeAsyncIterator()
        let received = try #require(await iterator.next())
        #expect(received.id == envelope.id)
        var outgoing: [String: String] = [:]
        propagation.inject(received, into: &outgoing)

        let handlerSpan = await withTracer(tracer) {
            await InstrumentationContext.$current.withValue(taskContext) {
                await TracingEventHandler().handle(received, name: "event.consume") { _ in
                    #expect(EventContext.currentEventID == received.id)
                    return InstrumentationContext.current?.otelSpanContext?.spanId
                }
            }
        }
        provider.forceFlush()

        let spans = exporter.getFinishedSpanItems()
        #expect(spans.count == 2)
        let producer = try #require(spans.first { $0.name == "event.publish" })
        let consumer = try #require(spans.first { $0.name == "event.consume" })
        #expect(producer.kind == .producer)
        #expect(producer.traceId == expectedParent.traceId)
        #expect(producer.parentSpanId == expectedParent.spanId)
        #expect(propagation.extract(from: outgoing).serviceContext?.otelSpanContext?.spanId == producer.spanId)
        #expect(consumer.kind == .consumer)
        #expect(consumer.traceId == producer.traceId)
        #expect(consumer.parentSpanId == producer.spanId)
        #expect(handlerSpan == consumer.spanId)
    }

    enum Consumption: CaseIterable, Sendable {
        case observe
        case consume
        case handleInLoop
    }

    @Test func httpTraceHelpersPreserveEventContextAndForwardTheConsumerSpan() async throws {
        enum RequestSource: EventContextKey {
            typealias Value = String
        }

        let exporter = InMemoryExporter()
        let provider = TracerProviderBuilder()
            .add(spanProcessor: SimpleSpanProcessor(spanExporter: exporter))
            .build()
        defer { provider.shutdown() }
        let tracer = OTelTracer(
            tracerProvider: provider,
            propagator: W3CTraceContextPropagator(),
            instrumentationName: "swift-event-bus"
        )
        let propagation = OpenTelemetryPropagation(instrument: tracer)
        let incoming = ["Traceparent": "00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01"]
        let upstream = try #require(propagation.extract(from: incoming).serviceContext?.otelSpanContext)
        var context = EventContextValues()
        context[RequestSource.self] = "orders"
        let parent = EventEnvelope(context: context, payload: SDKEvent())
        let bus = EventBus(instrumentation: [.tracing])
        let publisher: any EventPublisher = bus
        let handler = withTracer(tracer) {
            bus.observe(SDKEvent.self, limit: 1) { received in
                let headers = OpenTelemetryPropagation.traceHeaders(
                    for: received,
                    merging: ["Content-Type": "application/json", "TraceParent": "stale value"]
                )
                let forwarded = propagation.extract(from: headers).serviceContext?.otelSpanContext
                #expect(headers["Content-Type"] == "application/json")
                #expect(headers["TraceParent"] == nil)
                #expect(forwarded?.traceId == upstream.traceId)
                #expect(forwarded?.spanId == InstrumentationContext.current?.otelSpanContext?.spanId)
                #expect(received.correlationID == parent.correlationID)
                #expect(received.causationID == parent.id)
                #expect(received.context[RequestSource.self] == "orders")
                #expect(received.metadata["source"] == "http")
            }
        }

        let result = await withTracer(tracer) {
            await parent.withContext {
                publisher.publish(SDKEvent(), traceHeaders: incoming, metadata: ["source": "http"])
            }
        }
        bus.shutdown()
        await handler.value
        #expect(result.isAccepted)

        provider.forceFlush()
        let spans = exporter.getFinishedSpanItems()
        let producer = try #require(spans.first { $0.name == "event.publish" })
        let consumer = try #require(spans.first { $0.name == "event.consume" })
        #expect(producer.parentSpanId == upstream.spanId)
        #expect(consumer.parentSpanId == producer.spanId)

        let headers = ["Accept": "application/json"]
        let untraced = EventEnvelope(context: .init(), payload: SDKEvent())
        #expect(OpenTelemetryPropagation.traceHeaders(for: untraced, merging: headers) == headers)
    }

    @Test(.timeLimit(.minutes(1)), arguments: Consumption.allCases)
    func configuredBusTracesProtocolPublisherAndSubscriber(entryPoint: Consumption) async throws {
        let exporter = InMemoryExporter()
        let provider = TracerProviderBuilder()
            .add(spanProcessor: SimpleSpanProcessor(spanExporter: exporter))
            .build()
        let tracer = OTelTracer(
            tracerProvider: provider,
            propagator: W3CTraceContextPropagator(),
            instrumentationName: "swift-event-bus"
        )
        let propagation = OpenTelemetryPropagation(instrument: tracer)
        let context = propagation.extract(
            from: ["traceparent": "00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01"]
        )
        let parent = try #require(context.serviceContext?.otelSpanContext)
        let envelope = EventEnvelope(context: context, payload: SDKEvent())
        let (subscribed, signal) = AsyncStream<Void>.makeStream()
        let bus = EventBus(observer: SubscriptionObserver(ready: signal), instrumentation: [.tracing])
        let subscriber: any EventSubscriber = bus
        let publisher: any EventPublisher = bus

        let handle: @Sendable (EventEnvelope<SDKEvent>) async -> Void = { received in
            #expect(received.id == envelope.id)
            #expect(EventContext.currentEventID == received.id)
            let currentSpan = InstrumentationContext.current?.otelSpanContext
            #expect(currentSpan != nil)
            #expect(received.context.serviceContext?.otelSpanContext == currentSpan)
            #expect(EventContext.values.serviceContext?.otelSpanContext == currentSpan)
        }
        let consumption: Task<Void, Never>
        switch entryPoint {
        case .observe:
            consumption = withTracer(tracer) {
                subscriber.observe(SDKEvent.self, handler: handle)
            }
        case .consume:
            consumption = Task {
                await withTracer(tracer) {
                    await subscriber.consume(SDKEvent.self, handler: handle)
                }
            }
        case .handleInLoop:
            let subscription = subscriber.subscribe(to: SDKEvent.self)
            consumption = Task {
                await withTracer(tracer) {
                    defer { subscription.cancel() }
                    for await envelope in subscription {
                        await subscription.handle(envelope, operation: handle)
                    }
                }
            }
        }
        defer {
            consumption.cancel()
            bus.shutdown()
        }

        for await _ in subscribed {}
        #expect(withTracer(tracer) { publisher.publish(envelope) }.isAccepted)
        bus.shutdown()
        await consumption.value
        provider.forceFlush()

        let spans = exporter.getFinishedSpanItems()
        #expect(spans.count == 2)
        let producer = try #require(spans.first { $0.kind == .producer })
        let consumer = try #require(spans.first { $0.kind == .consumer })
        #expect(producer.name == "event.publish")
        #expect(producer.parentSpanId == parent.spanId)
        #expect(consumer.name == "event.consume")
        #expect(consumer.parentSpanId == producer.spanId)
        #expect(consumer.traceId == parent.traceId)
    }
#endif
