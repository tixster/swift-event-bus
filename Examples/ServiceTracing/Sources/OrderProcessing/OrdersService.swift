import EventBus
import Foundation

package struct OrderPlaced: Event, Codable {
    package static let eventName = "order.placed"
    package let orderID: String
}

package struct OrdersService: Sendable {
    private let publisher: any EventPublisher

    package init(publisher: any EventPublisher) {
        self.publisher = publisher
    }

    package func placeOrder(_ orderID: String, correlationID: UUID?, causationID: UUID?) throws {
        try validateOrderID(orderID)
        try enqueue(
            EventEnvelope(
                correlationID: correlationID,
                causationID: causationID,
                payload: OrderPlaced(orderID: orderID)
            ),
            on: publisher
        )
    }
}
