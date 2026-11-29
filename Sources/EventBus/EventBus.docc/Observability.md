# Observability and integrations

Configure logging, metrics, tracing, and Instruments for a bus.

## Instrument a bus

Enable the SwiftPM trait for each integration you need and select instrumentation at initialization. For example, with the `Observability` trait enabled:

```swift
import EventBus

let bus = EventBus(instrumentation: [.logging(), .metrics, .tracing])
```

Pass a custom ``EventBusObserver`` as `observer:` to receive lifecycle and delivery notifications alongside the configured instrumentation. Callbacks run synchronously outside the bus lock, may arrive concurrently, and can call back into the bus.

- **Logging.** `.logging()` uses `os.Logger` on Apple platforms and Swift Log elsewhere when the `SwiftLog` trait is enabled. In other configurations it uses `NoopLogger`. Pass your own ``EventLogger`` via `.logging(logger)`. Apple platforms mark metadata as private.
- **Metrics.** `.metrics` counts subscriptions, unsubscriptions, publications, duplicates, drops, rejections, and shutdowns. Counters include an `event_name` dimension when an event type is available. Bootstrap the Swift Metrics backend before using the bus.
- **Tracing.** `.tracing` records a producer span when publishing and consumer spans in `observe`, `consume`, and `subscription.handle`. Publishing prioritizes the current task's trace context. Handling prioritizes the envelope's trace context and passes the consumer span context to the handler.
- **Instruments.** With `OSSignposts` on Apple platforms, use `.signposts()` or supply an `OSSignposter` via `.signposts(signposter)`. Look for `EventBus.publish` and `EventBus.handle` intervals in the `EventBus` category. Handler intervals include time spent awaiting asynchronous work.

## Export OpenTelemetry spans and metrics

Enable `OpenTelemetrySDK` to use the official OpenTelemetry Swift tracing and metrics bridges. In the application target, add the `OpenTelemetrySdk` product and the chosen OTLP exporter from OpenTelemetry Swift 3.x. Enable the upstream `OTLPGRPC` trait for gRPC. Configure the Collector endpoint, authentication, and exporter lifecycle in the application.

Build a tracer provider with your configured span processor and call `OpenTelemetrySDKBackend.bootstrapTracing(tracerProvider:)`. If the global OpenTelemetry tracer provider is already registered, call `OpenTelemetrySDKBackend.bootstrapTracing()`. Configure metrics with `OpenTelemetrySDKBackend.bootstrapMetrics(meter:)` before the first publish. Bootstrap each global backend once during application startup. With Swift OTel, enable `OpenTelemetry`, call `OTel.bootstrap()`, and run its service with the application.

Use `OpenTelemetryPropagation.extract(from:)` to read incoming HTTP headers and supply the result as the envelope's `context:`. Publish the envelope and handle it with `observe` or `consume`. Use `propagation.inject(envelope, into: &headers)` in the handler to propagate the trace to an outgoing HTTP request. Header names are matched case-insensitively. The default SDK bridge and Swift OTel use W3C Trace Context.

Follow <doc:ServiceTracing> for a complete example of linking EventBus and HTTP spans across a SwiftUI app and two Hummingbird services.

On Apple platforms, `OpenTelemetrySDKBackend.addSignposts(to:)` adds an Instruments processor to a tracer provider. It works alongside configured exporters. Its intervals use the `OpenTelemetry` subsystem by default. Supply a custom `OSLog` via `log:` to change the subsystem and category. Choose one signpost source per operation to avoid duplicate intervals.

## Inject the bus into features and tests

Enable `Dependencies` to use `@Dependency(\.eventBus)`, `@Dependency(\.eventPublisher)`, or `@Dependency(\.eventSubscriber)`. All three resolve from the same bus in the current dependency scope. Override `$0.eventBus = EventBus()` in `withDependencies` to give a test its own isolated bus.
