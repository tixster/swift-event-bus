import EventBus
import Foundation

package enum OrderProcessingError: LocalizedError {
    case invalidOrderID
    case queueUnavailable

    package var errorDescription: String? {
        switch self {
        case .invalidOrderID: "Expected a nonempty orderID of at most 128 UTF-8 bytes"
        case .queueUnavailable: "Event could not be enqueued"
        }
    }
}

func validateOrderID(_ orderID: String) throws {
    guard !orderID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, orderID.utf8.count <= 128 else {
        throw OrderProcessingError.invalidOrderID
    }
}

func enqueue<E: Event>(_ envelope: EventEnvelope<E>, on publisher: any EventPublisher) throws {
    guard case let .accepted(report) = publisher.publish(envelope), report.enqueued == 1, report.dropped == 0 else {
        throw OrderProcessingError.queueUnavailable
    }
}
