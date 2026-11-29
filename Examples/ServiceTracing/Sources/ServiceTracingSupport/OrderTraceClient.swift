import EventBus
import Foundation
import Tracing

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

public struct OrderRequest: Event, Codable {
    public static let eventName = "order.requested"
    public let orderID: String
}

public func placeOrder(_ orderID: String) async throws -> String {
    let bus = EventBus(instrumentation: [.tracing])

    let subscription = bus.subscribe(to: OrderRequest.self)
    bus.publish(OrderRequest(orderID: orderID))
    bus.shutdown()

    for await envelope in subscription {
        return try await subscription.handle(envelope) {
            try await sendEvent($0, to: ordersURL)
        }
    }
    try Task.checkCancellation()
    throw OrderTraceError.eventUnavailable
}

package func sendEvent<E: Event & Encodable>(
    _ envelope: EventEnvelope<E>,
    to url: URL
) async throws -> String {
    try await withSpan(
        "POST \(url.path)",
        context: envelope.context.serviceContext ?? .topLevel,
        ofKind: .client
    ) { span in
        var request = URLRequest(url: url, timeoutInterval: 5)
        request.httpMethod = "POST"
        request.httpBody = try JSONEncoder().encode(envelope.payload)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(envelope.id.uuidString, forHTTPHeaderField: "X-Event-ID")
        request.setValue(envelope.correlationID.uuidString, forHTTPHeaderField: "X-Correlation-ID")
        request.setValue(envelope.causationID?.uuidString, forHTTPHeaderField: "X-Causation-ID")
        // Propagate the HTTP span so the next service is linked to this call.
        InstrumentationSystem.instrument.inject(span.context, into: &request, using: RequestHeaderInjector())
        guard let traceID = request.value(forHTTPHeaderField: "traceparent")?.split(separator: "-").dropFirst().first
        else {
            throw OrderTraceError.traceUnavailable
        }

        let (_, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        span.attributes["http.response.status_code"] = http.statusCode
        guard http.statusCode == 202 else { throw OrderTraceError.httpStatus(http.statusCode) }
        return String(traceID)
    }
}

private struct RequestHeaderInjector: Injector {
    func inject(_ value: String, forKey key: String, into request: inout URLRequest) {
        request.setValue(value, forHTTPHeaderField: key)
    }
}

package let ordersPort = 8080
package let billingPort = 8081

private let ordersURL = URL(string: "http://127.0.0.1:\(ordersPort)/orders")!

private enum OrderTraceError: LocalizedError {
    case eventUnavailable
    case traceUnavailable
    case httpStatus(Int)

    var errorDescription: String? {
        switch self {
        case .eventUnavailable: "The app could not receive its order event."
        case .traceUnavailable: "The app could not create a trace for this order."
        case .httpStatus(let code): "The orders service returned HTTP \(code)."
        }
    }
}
