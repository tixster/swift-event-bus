import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

public func loadTrace(_ traceID: String, local store: TraceStore) async throws -> [TraceSpan] {
    let deadline = ContinuousClock.now + .seconds(5)
    repeat {
        async let orders = fetchSpans(for: traceID, port: ordersPort)
        async let billing = fetchSpans(for: traceID, port: billingPort)
        let remoteSpans = try await orders + billing
        let spans = store.spans(for: traceID) + remoteSpans
        if let chain = completedChain(in: spans) {
            return chain
        }
        try await Task.sleep(for: .milliseconds(100))
    } while ContinuousClock.now < deadline

    throw TraceReadError.incomplete
}

private func fetchSpans(for traceID: String, port: Int) async throws -> [TraceSpan] {
    guard let url = URL(string: "http://127.0.0.1:\(port)/traces/\(traceID)") else {
        throw URLError(.badURL)
    }
    let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 2)
    let (data, response) = try await URLSession.shared.data(for: request)
    guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
    return try JSONDecoder().decode([TraceSpan].self, from: data)
}

private func completedChain(in spans: [TraceSpan]) -> [TraceSpan]? {
    guard
        let payment = spans.first(where: {
            $0.service == "billing" && $0.operation == "event.consume" && $0.eventName == "payment.authorized"
        })
    else {
        return nil
    }
    // The payment can end before an upstream span has been exported. Wait for every parent.
    var spansByID = Dictionary(spans.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    var chain = [payment]
    while let parentID = chain.last?.parentID {
        guard let parent = spansByID.removeValue(forKey: parentID) else { return nil }
        chain.append(parent)
    }
    return chain.reversed()
}

private enum TraceReadError: LocalizedError {
    case incomplete

    var errorDescription: String? {
        "The complete trace did not arrive in time. Check the orders and billing terminals."
    }
}
