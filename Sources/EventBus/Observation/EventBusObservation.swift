#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

public enum EventBusObservation: Sendable {

    case subscribed(
        subscriberID: UUID,
        eventName: String
    )

    case unsubscribed(
        subscriberID: UUID,
        eventName: String
    )

    case published(
        eventID: UUID,
        correlationID: UUID,
        eventName: String,
        report: DeliveryReport
    )

    case duplicate(
        eventID: UUID,
        eventName: String
    )

    case dropped(
        eventID: UUID,
        subscriberID: UUID,
        eventName: String
    )

    case rejected(
        eventID: UUID,
        eventName: String
    )

    case shutdown

}
