import Foundation
import OTelSwiftTracing
import OpenTelemetryApi
import OpenTelemetrySdk
import Tracing

public enum ChapterTraceUpdate: Sendable {
    case published(eventID: UUID, parentSpanID: String)
    case handled(spanID: String, duration: Duration)
}

public func withChapterTracing<Result: Sendable>(
    onSpanEnded: @escaping @Sendable (ChapterTraceUpdate) -> Void,
    operation: () async throws -> Result
) async rethrows -> Result {
    let provider = TracerProviderBuilder()
        .add(spanProcessor: ChapterSpanProcessor(onSpanEnded: onSpanEnded))
        .build()
    defer { provider.shutdown() }

    // Child tasks inherit this tracer for the lifetime of this download.
    return try await withTracer(OTelTracer(tracerProvider: provider), operation)
}

private struct ChapterSpanProcessor: SpanProcessor {
    let onSpanEnded: @Sendable (ChapterTraceUpdate) -> Void
    let isStartRequired = false
    let isEndRequired = true

    func onStart(parentContext: SpanContext?, span: any ReadableSpan) {}

    func onEnd(span: any ReadableSpan) {
        switch span.name {
        case "event.consume":
            onSpanEnded(.handled(spanID: span.context.spanId.hexString, duration: .seconds(span.latency)))
        case "event.publish":
            let data = span.toSpanData()
            if let parent = data.parentSpanId, case let .string(id) = data.attributes["event.id"],
                let eventID = UUID(uuidString: id)
            {
                onSpanEnded(.published(eventID: eventID, parentSpanID: parent.hexString))
            }
        default:
            break
        }
    }

    func shutdown(explicitTimeout: TimeInterval?) {}
    func forceFlush(timeout: TimeInterval?) {}
}
