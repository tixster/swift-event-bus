import EventBus

package struct PaymentAuthorized: Event {
    package static let eventName = "payment.authorized"
    package let orderID: String
}

package struct BillingService: Sendable {
    private let publisher: any EventPublisher
    private let authorizePayment: @Sendable (String) async throws -> Void

    package init(
        publisher: any EventPublisher,
        authorizePayment: @escaping @Sendable (String) async throws -> Void
    ) {
        self.publisher = publisher
        self.authorizePayment = authorizePayment
    }

    package func receive(_ order: EventEnvelope<OrderPlaced>) throws {
        try validateOrderID(order.payload.orderID)
        try enqueue(order, on: publisher)
    }

    package func process(_ order: OrderPlaced) async throws {
        try await authorizePayment(order.orderID)
        // The consumer's EventEnvelope supplies the correlation and causation IDs.
        try enqueue(EventEnvelope(payload: PaymentAuthorized(orderID: order.orderID)), on: publisher)
    }
}
