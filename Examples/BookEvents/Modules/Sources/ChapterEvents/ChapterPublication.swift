import EventBus
import Foundation

package extension EventPublisher {
    func publishChapterEvent<E: Event>(_ event: E) throws {
        try Task.checkCancellation()
        guard case let .accepted(delivery) = publish(event),
            delivery.enqueued == 1, delivery.dropped == 0
        else {
            throw ChapterDeliveryError(eventName: E.eventName)
        }
    }
}

private struct ChapterDeliveryError: LocalizedError {
    let eventName: String
    var errorDescription: String? { "\(eventName) could not be delivered." }
}
