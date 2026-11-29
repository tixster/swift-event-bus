import EventBus
import Foundation
import Logging
import OrderProcessing
import ServiceTracingSupport

func withOrderForwarder(
    subscriber: any EventSubscriber,
    billingURL: URL,
    logger: Logger,
    serving: () async throws -> Void
) async rethrows {
    try await withEventConsumer(
        subscriber.subscribe(to: OrderPlaced.self),
        handle: { envelope in
            do {
                _ = try await sendEvent(envelope, to: billingURL)
            } catch is CancellationError {
                return
            } catch {
                logger.error(
                    "Failed to forward order.placed",
                    metadata: ["event_id": "\(envelope.id)", "error": "\(error)"]
                )
            }
        },
        serving: serving
    )
}

func withBillingConsumers(
    subscriber: any EventSubscriber,
    service: BillingService,
    logger: Logger,
    serving: () async throws -> Void
) async rethrows {
    let logPayment: @Sendable (EventEnvelope<PaymentAuthorized>) async -> Void = { envelope in
        logger.info(
            "Payment authorized",
            metadata: [
                "order_id": "\(envelope.payload.orderID)",
                "correlation_id": "\(envelope.correlationID)",
                "causation_id": "\(envelope.causationID?.uuidString ?? "-")",
            ]
        )
    }
    try await withEventConsumer(subscriber.subscribe(to: PaymentAuthorized.self), handle: logPayment) {
        // Stop and drain orders first so they can still publish payment events.
        try await withEventConsumer(
            subscriber.subscribe(to: OrderPlaced.self),
            handle: { envelope in
                do {
                    try await service.process(envelope.payload)
                } catch is CancellationError {
                    return
                } catch {
                    logger.error(
                        "Failed to process order.placed",
                        metadata: ["event_id": "\(envelope.id)", "error": "\(error)"]
                    )
                }
            },
            serving: serving
        )
    }
}

private func withEventConsumer<E: Event>(
    _ subscription: EventSubscription<E>,
    handle: @escaping @Sendable (EventEnvelope<E>) async -> Void,
    serving: () async throws -> Void
) async rethrows {
    try await withThrowingTaskGroup(of: Void.self) { group in
        group.addTask {
            await subscription.consume(handler: handle)
        }
        // Closing the stream ends intake and lets the child drain buffered events.
        defer { subscription.cancel() }
        try await serving()
    }
}
