#if OpenTelemetry
    public import Tracing

    /// Propagates trace context through HTTP headers using the application's configured instrument.
    public struct OpenTelemetryPropagation: Sendable {
        private let instrument: any Instrument

        public init(instrument: any Instrument = InstrumentationSystem.instrument) {
            self.instrument = instrument
        }

        /// Merges incoming trace context with any event context supplied by the caller.
        public func extract(
            from headers: [String: String],
            into context: EventContextValues = .init()
        ) -> EventContextValues {
            var values = context
            var traceContext = values.serviceContext ?? .topLevel
            instrument.extract(headers, into: &traceContext, using: HTTPHeaders())
            values.serviceContext = traceContext
            return values
        }

        /// Injects the trace context carried by a published envelope into an outgoing request.
        public func inject<E: Event>(_ envelope: EventEnvelope<E>, into headers: inout [String: String]) {
            guard let context = envelope.context.serviceContext else { return }
            instrument.inject(context, into: &headers, using: HTTPHeaders())
        }

        private struct HTTPHeaders: Injector, Extractor {
            func extract(key: String, from carrier: [String: String]) -> String? {
                carrier[key] ?? carrier.first { $0.key.lowercased() == key.lowercased() }?.value
            }

            func inject(_ value: String, forKey key: String, into carrier: inout [String: String]) {
                let normalizedKey = key.lowercased()
                for existingKey in carrier.keys.filter({ $0.lowercased() == normalizedKey }) {
                    carrier.removeValue(forKey: existingKey)
                }
                carrier[normalizedKey] = value
            }
        }
    }
#endif
