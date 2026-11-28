#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

public struct LoggingEventBusObserver: EventBusObserver {

    private let logger: any EventLogger

    public init(logger: any EventLogger = DefaultLogger()) {
        self.logger = logger
    }

    public func record(_ observation: EventBusObservation) {
        switch observation {
        case let .subscribed(id, name):
            logger.log(
                level: .trace,
                message: "event.subscribed",
                metadata: [
                    "subscriber_id": id.uuidString,
                    "event_name": name,
                ]
            )
        case let .unsubscribed(id, name):
            logger.log(
                level: .trace,
                message: "event.unsubscribed",
                metadata: [
                    "subscriber_id": id.uuidString,
                    "event_name": name,
                ]
            )
        case let .published(id, correlationID, name, report):
            logger.log(
                level: .debug,
                message: "event.published",
                metadata: [
                    "event_id": id.uuidString,
                    "correlation_id": correlationID.uuidString,
                    "event_name": name,
                    "subscribers": String(report.subscribers),
                    "enqueued": String(report.enqueued),
                    "dropped": String(report.dropped),
                    "terminated": String(report.terminated),
                ]
            )
        case let .duplicate(id, name):
            logger.log(
                level: .debug,
                message: "event.duplicate",
                metadata: [
                    "event_id": id.uuidString,
                    "event_name": name,
                ]
            )
        case let .dropped(id, subscriberID, name):
            logger.log(
                level: .warning,
                message: "event.dropped",
                metadata: [
                    "event_id": id.uuidString,
                    "subscriber_id": subscriberID.uuidString,
                    "event_name": name,
                ]
            )
        case let .rejected(id, name):
            logger.log(
                level: .warning,
                message: "event.rejected",
                metadata: [
                    "event_id": id.uuidString,
                    "event_name": name,
                ]
            )
        case .shutdown:
            logger.log(
                level: .info,
                message: "eventbus.shutdown"
            )
        }
    }

}
