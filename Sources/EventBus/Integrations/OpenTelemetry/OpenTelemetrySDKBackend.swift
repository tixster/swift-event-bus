#if OpenTelemetrySDK
    import Metrics
    public import OpenTelemetryApi
    import OTelSwiftTracing
    import SwiftMetricsShim
    import Tracing

    #if canImport(Darwin) && canImport(os)
        public import OpenTelemetrySdk
        public import os
    #endif

    /// Connects the application's OpenTelemetry providers to the Swift observability APIs.
    public enum OpenTelemetrySDKBackend {
        /// Register once at startup, before creating publishers or propagating context.
        public static func bootstrapTracing(
            tracerProvider: any TracerProvider = OpenTelemetry.instance.tracerProvider,
            propagator: any TextMapPropagator = W3CTraceContextPropagator()
        ) {
            InstrumentationSystem.bootstrap(
                OTelTracer(
                    tracerProvider: tracerProvider,
                    propagator: propagator,
                    instrumentationName: "swift-event-bus"
                )
            )
        }

            /// Register once at startup if the application uses OpenTelemetry for Swift Metrics.
        public static func bootstrapMetrics(meter: any OpenTelemetryApi.Meter) {
            MetricsSystem.bootstrap(OpenTelemetrySwiftMetrics(meter: meter))
        }

        #if canImport(Darwin) && canImport(os)
            /// Adds Instruments intervals for spans created by this provider.
            /// Call once at startup. Any configured exporters continue to receive spans.
            public static func addSignposts(to tracerProvider: TracerProviderSdk, log: OSLog? = nil) {
                tracerProvider.addSpanProcessor(SDKSignpostProcessor(log: log))
            }
        #endif

    }
#endif
