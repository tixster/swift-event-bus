import EventBus
import Foundation
import OpenTelemetryApi
public import OpenTelemetrySdk

public struct TraceSpan: Codable, Identifiable, Sendable {
    public let id: String
    public let traceID: String
    public let parentID: String?
    public let service: String
    public let operation: String
    public let eventName: String?
    public let startedAt: TimeInterval
    public let endedAt: TimeInterval

    public var durationMilliseconds: Double {
        (endedAt - startedAt) * 1_000
    }
}

public final class TraceStore: @unchecked Sendable {
    private let lock = NSLock()
    private var recentSpans: [TraceSpan] = []

    public init() {}

    public func spans(for traceID: String) -> [TraceSpan] {
        lock.withLock {
            recentSpans.filter { $0.traceID == traceID }
        }
    }

    fileprivate func append(_ span: TraceSpan) {
        lock.withLock {
            recentSpans.append(span)
            if recentSpans.count > 512 {
                recentSpans.removeFirst()
            }
        }
    }
}

public func configureTracing(serviceName: String, store: TraceStore) -> TracerProviderSdk {
    let provider = TracerProviderBuilder()
        .with(resource: Resource(attributes: ["service.name": .string(serviceName)]))
        .add(
            spanProcessor: SimpleSpanProcessor(
                spanExporter: TerminalSpanExporter(serviceName: serviceName, store: store)
            )
        )
        .build()
    OpenTelemetrySDKBackend.bootstrapTracing(tracerProvider: provider)
    return provider
}

private final class TerminalSpanExporter: SpanExporter {
    let serviceName: String
    let store: TraceStore

    init(serviceName: String, store: TraceStore) {
        self.serviceName = serviceName
        self.store = store
    }

    func export(spans: [SpanData], explicitTimeout: TimeInterval?) -> SpanExporterResultCode {
        for data in spans {
            let operation: String
            if data.kind == .server, let method = data.attributes["http.request.method"]?.description {
                operation = "\(method) \(data.name)"
            } else {
                operation = data.name
            }
            let span = TraceSpan(
                id: data.spanId.hexString,
                traceID: data.traceId.hexString,
                parentID: data.parentSpanId?.hexString,
                service: serviceName,
                operation: operation,
                eventName: data.attributes["event.name"]?.description,
                startedAt: data.startTime.timeIntervalSince1970,
                endedAt: data.endTime.timeIntervalSince1970
            )
            store.append(span)
            let eventID = data.attributes["event.id"]?.description ?? "-"
            let duration = String(format: "%.3f", span.durationMilliseconds)
            let line =
                "[\(span.service)] \(span.operation) \(span.eventName ?? "-") duration_ms=\(duration) "
                + "trace_id=\(span.traceID) span_id=\(span.id) parent_span_id=\(span.parentID ?? "-") event_id=\(eventID)"
            writeDemoLine(line)
        }
        return .success
    }

    func flush(explicitTimeout: TimeInterval?) -> SpanExporterResultCode { .success }
    func shutdown(explicitTimeout: TimeInterval?) {}
}

private func writeDemoLine(_ line: String) {
    FileHandle.standardOutput.write(Data((line + "\n").utf8))
}
