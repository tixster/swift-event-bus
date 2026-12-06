# Observability and integrations

Configure logging, metrics, tracing, and Instruments for a bus.

## Instrument a bus

Enable the SwiftPM trait for each integration you need and select instrumentation at initialization. For example, with the `Observability` trait enabled:

```swift
import EventBus

let bus = EventBus(instrumentation: [.logging(), .metrics, .tracing])
```

- **Logging.** `.logging()` uses `os.Logger` on Apple platforms and Swift Log elsewhere when the `SwiftLog` trait is enabled. In other configurations it uses `NoopLogger`. Pass your own ``EventLogger`` via `.logging(logger)`. Apple platforms mark metadata as private.
- **Metrics.** `.metrics` counts subscriptions, unsubscriptions, publications, duplicates, drops, rejections, and shutdowns. Counters include an `event_name` dimension when an event type is available. Bootstrap the Swift Metrics backend before using the bus.
- **Tracing.** `.tracing` records a producer span when publishing and consumer spans in `observe`, `consume`, and `subscription.handle`. Publishing prioritizes the current task's trace context. Handling prioritizes the envelope's trace context and passes the consumer span context to the handler.
- **Instruments.** With `OSSignposts` on Apple platforms, use `.signposts()` or supply an `OSSignposter` via `.signposts(signposter)`. Look for `EventBus.publish` and `EventBus.handle` intervals in the `EventBus` category. Handler intervals include time spent awaiting asynchronous work.

## Register custom observers

Add one `.observer(...)` entry per custom ``EventBusObserver``. This example runs with the default package traits. One observer prints the `enqueued` count from the ``DeliveryReport``. The other records the publication and shutdown.

```swift
import EventBus

struct OrderPlaced: Event {
    static let eventName = "order.placed"
    let orderID: String
}

struct DeliveryObserver: EventBusObserver {
    func record(_ observation: EventBusObservation) {
        guard case let .published(_, _, name, report) = observation else { return }
        print("Delivery \(name) enqueued=\(report.enqueued)")
    }
}

struct AuditObserver: EventBusObserver {
    func record(_ observation: EventBusObservation) {
        switch observation {
        case let .published(_, _, name, _):
            print("Audit published \(name)")
        case .shutdown:
            print("Audit recorded shutdown")
        default:
            break
        }
    }
}

let bus = EventBus(instrumentation: [
    .observer(DeliveryObserver()),
    .observer(AuditObserver()),
])
let orders = bus.subscribe(to: OrderPlaced.self)
bus.publish(OrderPlaced(orderID: "ORD-42"))
bus.shutdown()

for await envelope in orders {
    print("Received order \(envelope.payload.orderID)")
}
```

Shutdown finishes the subscription so the loop reads the buffered order and exits. The example prints the following output.

```text
Delivery order.placed enqueued=1
Audit published order.placed
Audit recorded shutdown
Received order ORD-42
```

Each notification reaches the observers in configuration order, starting with any observer passed through `observer:`. Callbacks run synchronously outside the bus lock, may arrive concurrently across notifications, and can call back into the bus.

## Follow one request with OpenTelemetry

A trace identifies one request across processes. A span represents one operation within that trace. This example simulates an incoming HTTP request, publishes `order.placed`, then prints the `traceparent` header that the event handler would send to the next service.

Run the example on macOS. Enable the `OpenTelemetrySDK` trait on your EventBus dependency and link the executable target to `EventBus` and the `OpenTelemetrySdk` product from OpenTelemetry Swift. `bootstrapTracing` registers the SDK with Swift Distributed Tracing. `.tracing` enables the bus's publish and handler spans.

```swift
import EventBus
import OpenTelemetrySdk

struct OrderPlaced: Event {
    static let eventName = "order.placed"
    let orderID: String
}

let provider = TracerProviderBuilder().build()
OpenTelemetrySDKBackend.bootstrapTracing(tracerProvider: provider)
let bus = EventBus(instrumentation: [.tracing])

let handler = bus.observe(OrderPlaced.self, limit: 1) { envelope in
    let outgoingHeaders = OpenTelemetryPropagation.traceHeaders(for: envelope)
    print("Handling \(envelope.payload.orderID)")
    print("Outgoing traceparent \(outgoingHeaders["traceparent", default: "(missing)"])")
}

let incomingTraceparent = "00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01"
let incomingHeaders = ["traceparent": incomingTraceparent]
print("Incoming traceparent \(incomingTraceparent)")

bus.publish(OrderPlaced(orderID: "ORD-42"), traceHeaders: incomingHeaders)

await handler.value
bus.shutdown()
provider.shutdown()
```

1. `publish(_:traceHeaders:metadata:)` extracts the incoming trace context and adds it to the event envelope.
2. `publish` starts an `event.publish` span under the incoming span. Before running the observer, EventBus starts an `event.consume` span under `event.publish` and passes an envelope with the consumer span's context.
3. `OpenTelemetryPropagation.traceHeaders(for:)` builds the outgoing headers from the handler's envelope. The next service can read the header and start its server span under the consumer span.

```text
Incoming traceparent 00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01
Handling ORD-42
Outgoing traceparent 00-4bf92f3577b34da6a3ce929d0e0e4736-<consumer-span-id>-01
```

The second field is the shared trace ID. The third field is the span ID the receiving service uses as its parent. It contains the generated consumer span ID in the outgoing header. [W3C Trace Context](https://www.w3.org/TR/trace-context/#traceparent-header)

Pass existing request headers as `merging:` to retain fields such as `Content-Type`. Both helpers use the active tracing instrument and are available with the `OpenTelemetry` trait, which `OpenTelemetrySDK` includes.

If your HTTP client starts its own span for the outgoing request, inject that span's context at the send step. If your HTTP server already starts a span from the incoming headers, EventBus uses the current server span as the parent of `event.publish`.

Follow <doc:ServiceTracing> for a complete example of linking EventBus and HTTP spans across a SwiftUI app and two Hummingbird services.

## Export OpenTelemetry spans and metrics

Build the tracer provider with a span processor and an exporter, then pass that provider to `OpenTelemetrySDKBackend.bootstrapTracing(tracerProvider:)` at startup. If the global OpenTelemetry tracer provider is already registered, call `OpenTelemetrySDKBackend.bootstrapTracing()`. For Collector export, link your chosen OTLP exporter from OpenTelemetry Swift 3.x and configure its endpoint, authentication, and lifecycle in the application. Enable the upstream `OTLPGRPC` trait for gRPC.

Configure metrics with `OpenTelemetrySDKBackend.bootstrapMetrics(meter:)` before the first publish. Bootstrap each global backend once during application startup. With Swift OTel, enable `OpenTelemetry`, call `OTel.bootstrap()`, and run its service with the application.

On Apple platforms, `OpenTelemetrySDKBackend.addSignposts(to:)` adds an Instruments processor to a tracer provider. It works alongside configured exporters. Its intervals use the `OpenTelemetry` subsystem by default. Supply a custom `OSLog` via `log:` to change the subsystem and category. Choose one signpost source per operation to avoid duplicate intervals.

## Inject the bus into features and tests

Enable `Dependencies` to use `@Dependency(\.eventBus)`, `@Dependency(\.eventPublisher)`, or `@Dependency(\.eventSubscriber)`. All three resolve from the same bus in the current dependency scope. Override `$0.eventBus = EventBus()` in `withDependencies` to give a test its own isolated bus.

Register on the test bus before running the feature. The feature publishes through `eventPublisher`, and the test reads the result from its local subscription.

```swift
import Dependencies
import EventBus

struct ReminderDue: Event { let title: String }

struct ReminderFeature {
    @Dependency(\.eventPublisher) private var events

    func remind(_ title: String) {
        events.publish(ReminderDue(title: title))
    }
}

let testBus = EventBus()
let reminders = testBus.subscribe(to: ReminderDue.self)
withDependencies {
    $0.eventBus = testBus
} operation: {
    ReminderFeature().remind("Return library book")
}
testBus.shutdown()

let reminder = try await reminders.next()
precondition(reminder?.payload.title == "Return library book")
```
