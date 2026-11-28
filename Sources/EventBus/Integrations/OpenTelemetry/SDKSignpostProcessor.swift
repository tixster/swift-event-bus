#if OpenTelemetrySDK && canImport(Darwin) && canImport(os)
    #if canImport(FoundationEssentials)
        import FoundationEssentials
    #else
        import Foundation
    #endif
    public import OpenTelemetryApi
    import OpenTelemetrySdk
    public import os

    /// Records SDK span intervals in Instruments.
    final class SDKSignpostProcessor: SpanProcessor {
        private struct State: Sendable {
            var intervals: [SpanId: OSSignpostIntervalState] = [:]
            var stopped = false
        }

        let isStartRequired = true
        let isEndRequired = true

        private let signposter: OSSignposter
        private let state = AdaptiveLock(State())

        init(log: OSLog?) {
            signposter =
                log.map(OSSignposter.init(logHandle:))
                ?? OSSignposter(subsystem: "OpenTelemetry", category: .pointsOfInterest)
        }

        func onStart(parentContext: SpanContext?, span: any ReadableSpan) {
            guard signposter.isEnabled else { return }
            let id = span.context.spanId
            let name = span.name
            state.withLock { state in
                guard !state.stopped else { return }
                state.intervals[id] = signposter.beginInterval(
                    "Span",
                    id: signposter.makeSignpostID(),
                    "\(name, privacy: .public)"
                )
            }
        }

        func onEnd(span: any ReadableSpan) {
            let interval = state.withLock { $0.intervals.removeValue(forKey: span.context.spanId) }
            if let interval {
                signposter.endInterval("Span", interval)
            }
        }

        func forceFlush(timeout: TimeInterval?) {}

        func shutdown(explicitTimeout: TimeInterval?) {
            let intervals = state.withLock { state in
                state.stopped = true
                let intervals = Array(state.intervals.values)
                state.intervals.removeAll()
                return intervals
            }
            for interval in intervals {
                signposter.endInterval("Span", interval)
            }
        }
    }
#endif
